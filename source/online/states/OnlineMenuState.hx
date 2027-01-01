package online.states;

import backend.ClientPrefs;
import backend.Language;
import backend.WidescreenUtil;
import backend.ui.GamepadUiCursor;
import backend.ui.MiuixUI;
import backend.ui.MiuixUI.MiuixButton;
import backend.ui.MiuixUI.MiuixInputField;
import backend.ui.MiuixUI.MiuixSegmented;
import backend.ui.MiuixUI.MiuixStepper;
import backend.ui.MiuixUI.MiuixSwitch;
import backend.ui.PsychUIInputText;
import flixel.FlxCamera;
import flixel.FlxG;
import flixel.FlxSprite;
import flixel.group.FlxGroup;
import flixel.text.FlxText;
import flixel.tweens.FlxEase;
import flixel.tweens.FlxTween;
import flixel.util.FlxColor;
import lime.system.Clipboard;
import objects.Character;
import objects.HealthIcon;
import online.LanDiscovery;
import online.OnlineAvatarManager;
import online.OnlineCharPreviewUtil;
import online.OnlineManager;
import online.OnlineModSync;
import online.OnlineUiKit;
import online.OnlineVoiceChat;
import online.substates.OnlineVoiceConsentSubState;
import online.OnlineUiKit.OnlineCharPlaceholder;
import online.substates.OnlineAuthSubState;
import online.substates.OnlineCharacterSelectSubState;
import online.substates.OnlineErrorSubState;
import online.substates.OnlineRoomPasswordSubState;
import online.substates.OnlineFriendsSubState;
import online.substates.OnlineFullModConfirmSubState;
import online.substates.OnlineOnboardingSubState;
import online.substates.OnlineOnboardingSubState.OnlineNicknamePromptSubState;
import states.MainMenuState;

using StringTools;

class OnlineMenuState extends MusicBeatState
{
	public static var isPlayingLobbyTheme:Bool = false;
	static var _lobbyMusicSoundCache:openfl.media.Sound = null;
	static var _lobbyMusicLoading:Bool = false;
	static var _preWarmStage:Int = 0;

	public static function preWarmTick()
	{
		if (_preWarmStage >= 3) return;
		var st:Int = _preWarmStage++;
		try
		{
			if (st == 0)
			{
				// warm compact vector icons & header titles
				OnlineUiKit.makeCartoonIconSprite('gear', 0, 0, 24, null);
				OnlineUiKit.makeCartoonIconSprite('refresh', 0, 0, 18, null);
				OnlineUiKit.makeCartoonIconSprite('lock', 0, 0, 14, null);
				OnlineUiKit.makeCenteredCharIcon('dad', 26, null);
			}
			else if (st == 1)
			{
				// warm FNF header & section titles
				OnlineUiKit.makeCartoonTextSprite(0, 0, 0, 'ONLINE', 26, 0xFF38D2FF, LEFT, 2.4, 1.6, false, null);
				OnlineUiKit.makeCartoonTextSprite(0, 0, 0, 'HUB', 26, 0xFFFFFFFF, LEFT, 2.4, 1.6, false, null);
				OnlineUiKit.makeCartoonTextSprite(0, 0, 210, tr('online_open_rooms_title', 'OPEN ROOMS'), 20, 0xFFFFFFFF, LEFT, 2.2, 1.8, false, null);
			}
			else if (st == 2)
			{
				// off-thread decode: hub_stage_bg.jpg + onlineLobby.ogg + equipped player skin PNG
				#if sys
				var bgCacheKey = '__base__::images/online/hub_stage_bg.png';
				var sk:String = OnlineManager.getSkin();
				if (sk == null) sk = '';
				sk = sk.trim();
				var enabledModsSnap:Array<String> = #if MODS_ALLOWED backend.Mods.parseList().enabled.copy() #else [] #end;
				var musicPath:String = #if android null #else Paths.getPath('music/onlineLobby.ogg', SOUND, null, false) #end;
				var diskBg:String = null;
				for (cand in [
					'assets/shared/images/online/hub_stage_bg.jpg',
					'assets/shared/images/online/hub_stage_bg.png',
					Paths.getSharedPath('images/online/hub_stage_bg.jpg'),
					Paths.getSharedPath('images/online/hub_stage_bg.png')
				])
				{
					if (cand != null && cand.length > 0 && sys.FileSystem.exists(cand))
					{
						diskBg = cand;
						break;
					}
				}
				if (diskBg == null && !Paths.currentTrackedAssets.exists(bgCacheKey))
				{
					var assetBg = openfl.utils.Assets.exists('assets/shared/images/online/hub_stage_bg.jpg', IMAGE)
						? 'assets/shared/images/online/hub_stage_bg.jpg'
						: (openfl.utils.Assets.exists('assets/shared/images/online/hub_stage_bg.png', IMAGE) ? 'assets/shared/images/online/hub_stage_bg.png' : null);
					if (assetBg != null)
					{
						openfl.utils.Assets.loadBitmapData(assetBg, false).onComplete(function(bmp)
						{
							OnlineManager.runOnMain(function()
							{
								if (bmp != null && !Paths.currentTrackedAssets.exists(bgCacheKey))
									Paths.cacheBitmap('images/online/hub_stage_bg.png', null, bmp, true, bgCacheKey);
							});
						});
					}
				}
				var needDiskBg:Bool = (diskBg != null && !Paths.currentTrackedAssets.exists(bgCacheKey));
				var needMusic:Bool = (_lobbyMusicSoundCache == null && musicPath != null && sys.FileSystem.exists(musicPath));
				sys.thread.Thread.create(function()
				{
					var bgImg:lime.graphics.Image = needDiskBg ? OnlineCharPreviewUtil.decodeImageSafe(diskBg) : null;
					var musBuf:lime.media.AudioBuffer = needMusic ? OnlineCharPreviewUtil.decodeAudioSafe(musicPath) : null;
					var preSkin = OnlineCharPreviewUtil.preDecodeSkinImageOffThread(sk, enabledModsSnap);
					OnlineManager.runOnMain(function()
					{
						try
						{
							if (bgImg != null && !Paths.currentTrackedAssets.exists(bgCacheKey))
							{
								var bmp = openfl.display.BitmapData.fromImage(bgImg);
								if (bmp != null)
									Paths.cacheBitmap('images/online/hub_stage_bg.png', null, bmp, true, bgCacheKey);
							}
							if (musBuf != null)
							{
								if (_lobbyMusicSoundCache == null)
								{
									_lobbyMusicSoundCache = openfl.media.Sound.fromAudioBuffer(musBuf);
									if (_lobbyMusicSoundCache == null) try musBuf.dispose() catch (_:Dynamic) {}
								}
								else
								{
									try musBuf.dispose() catch (_:Dynamic) {}
								}
							}
							OnlineCharPreviewUtil.injectPreDecodedImage(preSkin, sk);
						}
						catch (_:Dynamic) {}
					});
				});
				// Android APK embedded fallback: pre-decode vanilla BOYFRIEND.png asynchronously when no disk file exists
				if ((sk.length == 0 || sk.toLowerCase() == 'bf') && !OnlineCharPreviewUtil.isSkinPreWarmed('bf'))
				{
					var bfAsset = 'assets/shared/images/BOYFRIEND.png';
					if (openfl.utils.Assets.exists(bfAsset, IMAGE))
					{
						openfl.utils.Assets.loadBitmapData(bfAsset, false).onComplete(function(bmp)
						{
							OnlineManager.runOnMain(function()
							{
								if (bmp != null && !Paths.currentTrackedAssets.exists('__base__::images/BOYFRIEND.png'))
								{
									var g = Paths.cacheBitmap('images/BOYFRIEND.png', null, bmp, true, '__base__::images/BOYFRIEND.png');
									if (g != null) OnlineCharPreviewUtil.markSkinPreWarmed('bf', '__base__::images/BOYFRIEND.png');
								}
							});
						});
					}
				}
				#end
			}
		}
		catch (_:Dynamic) {}
	}

	public static function playOnlineLobbyMusic()
	{
		try
		{
			if (!isPlayingLobbyTheme || FlxG.sound.music == null || !FlxG.sound.music.playing)
			{
				if (_lobbyMusicSoundCache != null)
				{
					FlxG.sound.playMusic(_lobbyMusicSoundCache, 0.65, true);
					isPlayingLobbyTheme = true;
					return;
				}
				#if android
				// Always read the APK-bundled lobby music so stale extracted files or mods never override it.
				if (openfl.utils.Assets.exists('assets/shared/music/onlineLobby.ogg', SOUND))
				{
					var bundledLobby = openfl.utils.Assets.getSound('assets/shared/music/onlineLobby.ogg', false);
					if (bundledLobby != null)
					{
						_lobbyMusicSoundCache = bundledLobby;
						FlxG.sound.playMusic(_lobbyMusicSoundCache, 0.65, true);
						isPlayingLobbyTheme = true;
						return;
					}
				}
				FlxG.sound.playMusic(Paths.music('onlineLobby', false), 0.65, true);
				isPlayingLobbyTheme = true;
				#elseif sys
				if (_lobbyMusicLoading) return;
				_lobbyMusicLoading = true;
				var path:String = Paths.getPath('music/onlineLobby.ogg', SOUND, null, false);
				sys.thread.Thread.create(function()
				{
					var buf:lime.media.AudioBuffer = OnlineCharPreviewUtil.decodeAudioSafe(path);
					OnlineManager.runOnMain(function()
					{
						_lobbyMusicLoading = false;
						if (!Std.isOfType(FlxG.state, OnlineMenuState) && !Std.isOfType(FlxG.state, OnlineRoomState))
						{
							if (buf != null) try buf.dispose() catch (_:Dynamic) {}
							return;
						}
						try
						{
							if (buf != null)
							{
								if (_lobbyMusicSoundCache == null)
								{
									_lobbyMusicSoundCache = openfl.media.Sound.fromAudioBuffer(buf);
									if (_lobbyMusicSoundCache == null) try buf.dispose() catch (_:Dynamic) {}
								}
								else
								{
									try buf.dispose() catch (_:Dynamic) {}
								}
								if (_lobbyMusicSoundCache != null)
									FlxG.sound.playMusic(_lobbyMusicSoundCache, 0.65, true);
							}
							else
							{
								FlxG.sound.playMusic(Paths.music('onlineLobby', false), 0.65, true);
							}
							isPlayingLobbyTheme = true;
						}
						catch (_:Dynamic) {}
					});
				});
				#else
				FlxG.sound.playMusic(Paths.music('onlineLobby', false), 0.65, true);
				isPlayingLobbyTheme = true;
				#end
			}
		}
		catch (_:Dynamic) {}
	}

	public static function restoreFreakyMenuMusic()
	{
		try
		{
			isPlayingLobbyTheme = false;
			Paths.playMenuMusic(0.7, true);
			Conductor.bpm = 102;
		}
		catch (_:Dynamic) {}
	}

	var _initialNotice:String;
	var camUI:FlxCamera;
	var _ox:Float = 0;
	var _oy:Float = 0;
	var _panelW:Int = 1220;

	var curTab:Int = 0; // 0 = unified online HUB, 1 = create room modal overlay, 2 = settings & cache

	// header dynamic controls
	var headerGroup:FlxGroup;
	var _lobbySlotGroup:FlxGroup;
	var _serverMenuBtnsGroup:FlxGroup;
	var _headerLbGroup:FlxGroup;
	var _headerGlobeGroup:FlxGroup;
	var _baseLbX:Float = 0;
	var _baseGlobeX:Float = 0;
	var _lobbySlotAnchorX:Float = 0;
	var _prevOnServerInfoUpdated:Void->Void = null;
	var headerSubTxt:FlxText;
	var statusDot:FlxSprite;
	var statusLabel:FlxText;
	var headerFriendsBtn:MiuixButton;
	var headerFriendsBadgeBg:FlxSprite;
	var headerFriendsBadgeTxt:FlxText;
	var headerSettingsBtn:MiuixButton;
	var inviteBannerGroup:FlxGroup;
	var inviteBannerTxt:FlxText;
	var noticeBg:FlxSprite;
	var noticeLabel:FlxText;
	var _pulsePhase:Float = 0;

	// main view containers
	var tabHubGroup:FlxGroup;
	var tabCreateGroup:FlxGroup;
	var tabCreateMainGroup:FlxGroup;
	var tabSettingsGroup:FlxGroup;

	// unified HUB dynamic refs (left character + profile card, right rooms browser + quick code)
	var _hubClickZones:Array<{x:Float, y:Float, w:Int, h:Int, bg:FlxSprite, normalCol:Int, hoverCol:Int, wasOver:Bool, onClick:Void->Void}> = [];
	var hubCharGroup:FlxGroup;
	var _hubCharActor:Character = null;
	var _hubCharGrounded:OnlineCharPreviewUtil.GroundedCharResult = null;
	var _hubDanceTimer:Float = 0;
	var _hubCharCenterX:Float = 0;
	var _hubCharFloorY:Float = 0;
	var hubAvatarGroup:FlxGroup;
	var _hubAvatarCx:Float = 0;
	var _hubAvatarCy:Float = 0;
	var _lastHubAvatarKey:String = '__INIT__';
	var _lastAvatarVer:Int = -1;
	var hubUserTxt:FlxText;
	var hubSkinTxt:FlxText;
	var hubRankTxt:FlxText;
	var _hubRankFetchedFor:String = '';
	var hubCodeField:MiuixInputField;

	// unified rooms browser refs (lives inside tabHubGroup)
	var _roomFilterMode:Int = 0; // 0 = all, 1 = friends, 2 = local Wi-Fi
	var roomsFilterSeg:MiuixSegmented;
	var refreshListBtn:MiuixButton;
	var roomsListGroup:FlxGroup;
	var roomsEmptyGroup:FlxGroup;
	var roomsEmptyTitle:FlxText;
	var roomsEmptySub:FlxText;
	var roomsFooterTxt:FlxText;
	var roomsPrevBtn:MiuixButton;
	var roomsNextBtn:MiuixButton;
	var _roomsPanelX:Float = 0;
	var _roomsPanelY:Float = 0;
	var _roomsPanelW:Int = 834;
	var _roomsPanelH:Int = 520;
	var _roomScroll:Int = 0;
	var _roomAutoRefreshTimer:Float = 0.0;
	var _lastRoomListSig:String = '';
	var _lastFilterCountsSig:String = '';
	var _lanRooms:Array<LanDiscoveredRoom> = [];
	var _cloudAutoConnectSilent:Bool = true;

	// compact create room modal refs (curTab == 1)
	var _createIsLan:Bool = false;
	var _createIsPrivate:Bool = false;
	var _createMaxPlayers:Int = 4;
	var _createAllowSkins:Bool = true;
	var _createWinCondIdx:Int = 0;
	var _createAdvOpen:Bool = false;
	var _tabSwitchLockFrames:Int = 0;
	var _createModalRect:{x:Float, y:Float, w:Int, h:Int} = null;
	var createAdvGroup:FlxGroup;
	var createAdvBtn:MiuixButton;
	var createPlayersSeg:MiuixSegmented;
	var createPrivacySeg:MiuixSegmented;
	var createConnSeg:MiuixSegmented;
	var createSkinsSeg:MiuixSegmented;
	var createWinSeg:MiuixSegmented;
	var createPassLabel:FlxText;
	var createPublicHintTxt:FlxText;
	var createPinBtn:MiuixButton;
	var createRulesSummaryTxt:FlxText;
	var fairLockSwitch:MiuixSwitch;
	var roomNameField:MiuixInputField;
	var roomPassField:MiuixInputField;
	var syncModeSeg:MiuixSegmented;
	var syncModeDescTxt:FlxText;
	var streamOptSeg:MiuixSegmented;
	var streamOptDescTxt:FlxText;
	var shadersModeSeg:MiuixSegmented;
	var customSkinsSwitch:MiuixSwitch;
	var createRoomBtn:MiuixButton;

	inline static function tr(key:String, def:String, ?vals:Array<Dynamic>):String
		return Language.getPhrase(key, def, vals);

	// tab 2: profile, skin & cache
	var nickField:MiuixInputField;
	var profileIconGroup:FlxGroup;
	var _profileIconCenterX:Float = 0;
	var _profileIconCenterY:Float = 0;
	var skinTitleTxt:FlxText;
	var skinSummaryTxt:FlxText;
	var skinKindPillBg:FlxSprite;
	var skinKindPillTxt:FlxText;
	var settingsAccTitleTxt:FlxText;
	var settingsAccSubTxt:FlxText;
	var connectBtn:MiuixButton;
	var switchLanBtn:MiuixButton;
	var serverUrlField:MiuixInputField;
	var serverApplyBtn:MiuixButton;
	var serverDefaultBtn:MiuixButton;
	var lanHintTxt:FlxText;
	var copyLanIpBtn:MiuixButton;
	var lanRefreshIpBtn:MiuixButton;
	#if windows
	var firewallAllowBtn:MiuixButton;
	#end
	var cloudInfoTxt:FlxText;
	var cacheUsageBigTxt:FlxText;
	var cacheDetailTxt:FlxText;
	var cacheBarFill:FlxSprite;
	var _cacheBarMaxW:Int = 480;
	var shadersDescTxt:FlxText;
	var _cachedLanIp:String = '';
	var _joiningLanAddr:String = '';
	var _fwAllowed:Bool = false;
	var _createTabBuilt:Bool = false;
	var _settingsTabBuilt:Bool = false;
	var _deferredNetStarted:Bool = false;
	var _backdropGroup:FlxGroup;
	var _hubBlurBackdrop:openfl.display.BitmapData = null;
	var _hubGlassCards:Array<{spr:FlxSprite, x:Float, y:Float, w:Int, h:Int, r:Float, tint:Int, rim:Int, rimW:Float, sheen:Float}> = [];
	var _hubGlassBtns:Array<{btn:MiuixButton, r:Float, fill:Int, hov:Int, rim:Int, hRim:Int, txt:Int}> = [];
	var _ownedHubGlassGfxs:Array<flixel.graphics.FlxGraphic> = [];
	var _ownedRoomListGlassGfxs:Array<flixel.graphics.FlxGraphic> = [];

	static function destroyOwnedHubGlassGfxs(list:Array<flixel.graphics.FlxGraphic>)
	{
		if (list == null || list.length == 0) return;
		for (g in list)
		{
			if (g != null && !g.isDestroyed && g.useCount <= 0)
			{
				try { Paths.destroyGraphic(g); } catch (_:Dynamic) {}
			}
		}
	}
	var _lastHubSkin:String = '__INIT__';
	var _hubCharGen:Int = 0;
	var _lastSettingsIconSkin:String = '__INIT__';
	var _lastStatusStr:String = '';
	var _lastStatusCol:Int = -1;
	var _lastCloudInfoStr:String = '';
	var _lastConnBtnState:Int = -1;
	var _initialTab:Int = 0;
	var _builtThemeDark:Bool = true;
	var _themePollTimer:Float = 0.0;
	var _wasSubStateOpen:Bool = false;

	public function new(?notice:String = '', ?initialTab:Int = 0)
	{
		super();
		_initialNotice = notice != null ? notice : '';
		_initialTab = initialTab;
	}

	override function create()
	{
		super.create();
		_builtThemeDark = OnlineUiKit.isDarkMode;
		backend.CrashRecoveryUtil.recordContext('OnlineMenuState', '', '');
		FlxG.mouse.visible = true;
		persistentUpdate = true;
		playOnlineLobbyMusic();

		#if DISCORD_ALLOWED
		DiscordClient.changePresence("Multiplayer Hub", null);
		#end

		if (OnlineManager.isLanMode && OnlineManager.room == null)
			OnlineManager.setLanMode(false);

		camUI = initPsychCamera();
		camUI.bgColor = OnlineUiKit.BG_CANVAS;

		_panelW = Std.int(Math.min(FlxG.width - 44, 1220));
		_ox = Math.floor((FlxG.width - _panelW) * 0.5);
		_oy = 14;

		buildBackdrop();
		buildHubTab();
		tabSettingsGroup = new FlxGroup();
		tabSettingsGroup.visible = false;
		tabSettingsGroup.active = false;
		add(tabSettingsGroup);
		buildTopHeader();
		tabCreateGroup = new FlxGroup();
		tabCreateGroup.visible = false;
		tabCreateGroup.active = false;
		add(tabCreateGroup);
		buildBottomToast();

		switchTab(_initialTab);

		OnlineManager.onAccountUpdated = function()
		{
			if (!exists || !alive) return;
			refreshAccountAndFriendsButtons();
			rebuildUnifiedRoomList();
			maybePromptVoiceConsent();
		};
		online.OnlineServerExt.setOnExtUpdated(function()
		{
			if (!exists || !alive) return;
			_lastRoomListSig = '';
			rebuildUnifiedRoomList();
			refreshLobbySlotButton();
		});
		_prevOnServerInfoUpdated = online.OnlineServerInfo.onUpdated;
		online.OnlineServerInfo.onUpdated = function()
		{
			if (_prevOnServerInfoUpdated != null) _prevOnServerInfoUpdated();
			if (!exists || !alive) return;
			refreshLobbySlotButton();
		};
		refreshLobbySlotButton();
		OnlineManager.onFriendsUpdated = function()
		{
			if (!exists || !alive) return;
			refreshAccountAndFriendsButtons();
			_lastRoomListSig = '';
			rebuildUnifiedRoomList();
		};
		OnlineManager.onRoomInviteReceived = function(inv:OnlineRoomInvite)
		{
			if (!exists || !alive) return;
			FlxG.sound.play(Paths.sound('scrollMenu'), 0.65);
			refreshInviteBanner();
		};

		OnlineManager.onConnectedChanged = function(isConn:Bool)
		{
			if (!exists || !alive) return;
			if (isConn) _cloudAutoConnectSilent = false;
			if (!isConn && !OnlineManager.connecting) _joiningLanAddr = '';
			refreshConnectionStatus();
			if (isConn && !OnlineManager.isLanMode)
				OnlineManager.requestRoomList();
			else
				rebuildUnifiedRoomList();
		};
		OnlineManager.onServerStatsUpdated = function()
		{
			if (!exists || !alive) return;
			refreshConnectionStatus();
		};
		OnlineManager.onRoomListUpdated = function(_)
		{
			if (!exists || !alive) return;
			refreshConnectionStatus();
			rebuildUnifiedRoomList();
		};
		OnlineManager.onRoomJoined = function()
		{
			var _j0:Float = haxe.Timer.stamp();
			_joiningLanAddr = '';
			#if sys
			LanDiscovery.stopScanning();
			#end
			var _j1:Float = haxe.Timer.stamp();
			PsychUIInputText.focusOn = null;
			flixel.addons.transition.FlxTransitionableState.skipNextTransIn = true;
			flixel.addons.transition.FlxTransitionableState.skipNextTransOut = true;
			MusicBeatState.switchState(new OnlineRoomState());
			var _j2:Float = haxe.Timer.stamp();
			if (Math.round((_j2 - _j0) * 1000) >= 15)
				OnlineManager.logFreeze('ONL:JOIN_CB', 'stopScan=' + Math.round((_j1 - _j0) * 1000) + 'ms switch=' + Math.round((_j2 - _j1) * 1000) + 'ms');
		};
		OnlineManager.onErrorMessage = function(msg:String)
		{
			if (!exists || !alive) return;
			var wasLanAttempt = OnlineManager.isLanMode || _joiningLanAddr.length > 0;
			_joiningLanAddr = '';
			if (_cloudAutoConnectSilent && !wasLanAttempt)
			{
				refreshConnectionStatus();
				rebuildUnifiedRoomList();
				return;
			}
			#if sys
			if (wasLanAttempt) LanDiscovery.startScanning();
			#end
			showNotice(msg, OnlineUiKit.ACCENT_RED_TXT);
			refreshConnectionStatus();
			rebuildUnifiedRoomList();
		};
		OnlineManager.onDetailedError = function(title:String, details:String)
		{
			if (!exists || !alive) return;
			if (subState != null) closeSubState();
			openSubState(new OnlineErrorSubState(title, details));
		};
		if (OnlineManager.pendingDetailedError != null)
		{
			var pe = OnlineManager.pendingDetailedError;
			OnlineManager.pendingDetailedError = null;
			openSubState(new OnlineErrorSubState(pe.title, pe.details));
		}
		OnlineManager.onRoomPasswordRequired = function(errMsg:String)
		{
			if (!exists || !alive) return;
			_joiningLanAddr = '';
			#if sys
			if (OnlineManager.isLanMode) LanDiscovery.startScanning();
			#end
			refreshConnectionStatus();
			rebuildUnifiedRoomList();
			promptRoomPassword(OnlineManager.getLastJoinTitle(), errMsg, function(pass:String)
			{
				OnlineManager.retryLastJoinWithPassword(pass);
			});
		};
		#if sys
		LanDiscovery.onRoomsChanged = function(rooms)
		{
			if (!exists || !alive) return;
			_lanRooms = rooms != null ? rooms : [];
			rebuildUnifiedRoomList();
		};
		#end

		// never block create with synchronous network/JNI interface queries
		#if sys
		_lanRooms = LanDiscovery.getDiscoveredRooms();
		#end

		// iOS-style entrance fade when arriving via instant handoff
		if (!ClientPrefs.data.reduceMotion && camUI != null)
		{
			camUI.alpha = 0.0;
			FlxTween.tween(camUI, {alpha: 1.0}, 0.16, {ease: FlxEase.cubeOut});
		}

		refreshConnectionStatus();
		refreshAccountAndFriendsButtons();
		refreshInviteBanner();
		rebuildUnifiedRoomList();

		if (!ClientPrefs.data.onlineCustomSkinsPromptSeen || !ClientPrefs.data.onlineTermsAccepted)
		{
			if (OnlineManager.connected || OnlineManager.connecting)
				OnlineManager.disconnect();
			refreshConnectionStatus();
			refreshAccountAndFriendsButtons();
			openSubState(new OnlineOnboardingSubState(
				function()
				{
					if (!exists || !alive) return;
					if (customSkinsSwitch != null) customSkinsSwitch.checked = ClientPrefs.data.onlineCustomSkins;
					if (OnlineManager.connected && !OnlineManager.isLanMode)
					{
						_cloudAutoConnectSilent = false;
						OnlineManager.requestRoomList();
					}
					else if (!OnlineManager.connecting && !OnlineManager.isLanMode)
					{
						_cloudAutoConnectSilent = true;
						OnlineManager.connectAuto(function()
						{
							if (!exists || !alive || OnlineManager.isLanMode) return;
							_cloudAutoConnectSilent = false;
							OnlineManager.requestRoomList();
						});
					}
					maybePromptRequiredNickname(maybePromptVoiceConsent);
				},
				function()
				{
					restoreFreakyMenuMusic();
					MusicBeatState.switchState(new MainMenuState());
				}
			));
		}
		else
		{
			if (OnlineManager.connected && !OnlineManager.isLanMode)
			{
				_cloudAutoConnectSilent = false;
				OnlineManager.requestRoomList();
			}
			else if (!OnlineManager.connecting && !OnlineManager.isLanMode)
			{
				_cloudAutoConnectSilent = true;
				OnlineManager.connectAuto(function()
				{
					if (!exists || !alive || OnlineManager.isLanMode) return;
					_cloudAutoConnectSilent = false;
					OnlineManager.requestRoomList();
				});
			}
			maybePromptRequiredNickname(maybePromptVoiceConsent);
		}
	}

	function maybePromptRequiredNickname(?afterDone:Void->Void):Bool
	{
		if (!exists || !alive || subState != null) return false;
		if (!OnlineManager.needsCustomNickname())
		{
			if (afterDone != null) afterDone();
			return false;
		}
		PsychUIInputText.focusOn = null;
		openSubState(new OnlineNicknamePromptSubState(function(newNick:String)
		{
			if (!exists || !alive) return;
			if (nickField != null && newNick != null && newNick.length > 0)
				nickField.text = newNick;
			if (roomNameField != null && newNick != null && newNick.length > 0)
			{
				var curR:String = roomNameField.text != null ? roomNameField.text.trim() : '';
				if (curR.length == 0 || ~/^player[0-9]*'s room$/i.match(curR))
					roomNameField.text = newNick + "'s Room";
			}
			refreshAccountAndFriendsButtons();
			if (afterDone != null) afterDone();
		}));
		return true;
	}

	var _voicePromptOpenedOnce:Bool = false;
	function maybePromptVoiceConsent()
	{
		if (!exists || !alive || subState != null) return;
		if (!OnlineVoiceChat.needsConsentPrompt()) return;
		if (_voicePromptOpenedOnce && ClientPrefs.data.onlineVoiceConsent != 0) return;
		_voicePromptOpenedOnce = true;
		openSubState(new OnlineVoiceConsentSubState(function(accepted:Bool)
		{
			if (!exists || !alive) return;
			showNotice(
				accepted
					? tr('online_voice_enabled_notice', 'Voice Chat enabled! Tap the Mic button inside a room to speak.')
					: tr('online_voice_muted_notice', 'Voice Chat muted. You can enable it anytime from the Mic button.'),
				accepted ? OnlineUiKit.ACCENT_GREEN_TXT : OnlineUiKit.TXT_SECONDARY
			);
		}));
	}

	function buildBackdrop()
	{
		_backdropGroup = new FlxGroup();
		add(_backdropGroup);

		// instant Miuix Light/Dark surface veil on frame 1 (0 ms)
		var gradTop:Int = 0xFF0A0E1A;
		var gradBot:Int = 0xFF060912;
		var veilAlpha:Float = 0.16;
		var grad = OnlineUiKit.makeVGradient(0, 0, FlxG.width, FlxG.height, gradTop, gradBot, camUI);
		_backdropGrad = grad;
		_lastBackdropW = FlxG.width;
		_lastBackdropH = FlxG.height;
		add(grad);

		var cacheKey = '__base__::images/online/hub_stage_bg.png';
		var attachBg = function(g:flixel.graphics.FlxGraphic, animate:Bool):Void
		{
			if (!exists || !alive || _backdropGroup == null || !Paths.isGraphicValid(g)) return;
			var bg = new FlxSprite().loadGraphic(g);
			bg.active = false;
			bg.antialiasing = true;
			bg.scrollFactor.set();
			bg.cameras = [camUI];
			WidescreenUtil.fitCoverBackground(bg);
			_backdropBg = bg;
			_backdropGroup.add(bg);
			if (g.bitmap != null && g.bitmap.readable && g.bitmap.image != null)
				rebuildHubBlurBackdrop(g.bitmap);
			else if (_hubBlurBackdrop == null)
				ensureHubBlurFromDisk();
			if (animate)
			{
				bg.alpha = 0;
				FlxTween.tween(bg, {alpha: 1.0}, 0.22, {ease: FlxEase.quadOut});
				FlxTween.tween(grad, {alpha: veilAlpha}, 0.22, {ease: FlxEase.quadOut});
			}
			else
			{
				grad.alpha = veilAlpha;
			}
		};

		var cachedGfx = Paths.currentTrackedAssets.get(cacheKey);
		if (Paths.isGraphicValid(cachedGfx))
		{
			attachBg(cachedGfx, false);
			return;
		}

		var finishFromBitmap = function(bmp:openfl.display.BitmapData):Void
		{
			if (!exists || !alive || _backdropGroup == null || bmp == null) return;
			try
			{
				// Build blurred backdrop BEFORE cacheBitmap may dispose CPU pixels on low-RAM Android
				if (bmp.readable && bmp.image != null)
					rebuildHubBlurBackdrop(bmp);
				var g = Paths.cacheBitmap('images/online/hub_stage_bg.png', null, bmp, true, cacheKey);
				if (Paths.isGraphicValid(g))
					attachBg(g, true);
			}
			catch (_:Dynamic) {}
		};

		var fallbackLoadAsync = function():Void
		{
			var assetCandidates = [
				'assets/shared/images/online/hub_stage_bg.jpg',
				'assets/shared/images/online/hub_stage_bg.png'
			];
			var foundAsset:String = null;
			for (aid in assetCandidates)
			{
				if (openfl.utils.Assets.exists(aid, IMAGE))
				{
					foundAsset = aid;
					break;
				}
			}
			if (foundAsset != null)
			{
				openfl.utils.Assets.loadBitmapData(foundAsset, false).onComplete(function(bmp)
				{
					OnlineManager.runOnMain(function() finishFromBitmap(bmp));
				}).onError(function(_)
				{
					OnlineManager.runOnMain(function()
					{
						if (!exists || !alive) return;
						var prevB = Paths.bypassMods;
						Paths.bypassMods = true;
						var g = Paths.image('online/hub_stage_bg');
						if (g == null) g = Paths.image('menuDesat');
						Paths.bypassMods = prevB;
						if (Paths.isGraphicValid(g)) attachBg(g, true);
					});
				});
			}
			else
			{
				var prevB = Paths.bypassMods;
				Paths.bypassMods = true;
				var g = Paths.image('online/hub_stage_bg');
				if (g == null) g = Paths.image('menuDesat');
				Paths.bypassMods = prevB;
				if (Paths.isGraphicValid(g)) attachBg(g, true);
			}
		};

		#if sys
		var diskPath:String = null;
		for (cand in [
			'assets/shared/images/online/hub_stage_bg.jpg',
			'assets/shared/images/online/hub_stage_bg.png',
			Paths.getSharedPath('images/online/hub_stage_bg.jpg'),
			Paths.getSharedPath('images/online/hub_stage_bg.png')
		])
		{
			if (cand != null && cand.length > 0 && sys.FileSystem.exists(cand))
			{
				diskPath = cand;
				break;
			}
		}
		if (diskPath != null)
		{
			sys.thread.Thread.create(function()
			{
				var img:lime.graphics.Image = OnlineCharPreviewUtil.decodeImageSafe(diskPath);
				OnlineManager.runOnMain(function()
				{
					if (!exists || !alive || _backdropGroup == null) return;
					if (img != null)
						finishFromBitmap(openfl.display.BitmapData.fromImage(img));
					else
						fallbackLoadAsync();
				});
			});
		}
		else
		{
			fallbackLoadAsync();
		}
		#else
		fallbackLoadAsync();
		#end
	}

	static function makeHubGameTxt(x:Float, y:Float, w:Float, text:String, size:Int, color:Int = 0xFFF8FAFF, align:FlxTextAlign = LEFT, useVcr:Bool = false, ?cam:FlxCamera):FlxText
	{
		var dpi:Float = MiuixUI.getUiTextDpi();
		var t = new backend.ui.HiDpiFlxText(x, y, w, text, size, dpi);
		if (useVcr)
		{
			t.setFormat(Paths.font('vcr.ttf'), Std.int(Math.round(size * dpi)), color, align, FlxTextBorderStyle.OUTLINE, 0xFF0C0D14);
			t.borderSize = Math.max(1.5, dpi);
		}
		else
		{
			t.setFormat(Paths.resolveUiFontForText(text), Std.int(Math.round(size * dpi)), color, align, FlxTextBorderStyle.OUTLINE, 0xFF0C0D14);
			t.bold = true;
			t.borderSize = Math.max(2.0, dpi * 1.25);
		}
		t.antialiasing = true;
		t.active = false;
		t.scrollFactor.set();
		if (cam != null) t.cameras = [cam];
		return t;
	}

	static function formatSkinDisplay(sk:String):String
	{
		var clean = (sk != null) ? sk.trim() : '';
		if (clean.length == 0 || clean.toLowerCase() == 'default')
			return tr('online_skin_default_word', 'DEFAULT');
		return clean;
	}

	function ensureHubBlurFromDisk()
	{
		#if sys
		for (cand in [
			'assets/shared/images/online/hub_stage_bg.jpg',
			'assets/shared/images/online/hub_stage_bg.png',
			Paths.getSharedPath('images/online/hub_stage_bg.jpg'),
			Paths.getSharedPath('images/online/hub_stage_bg.png')
		])
		{
			if (cand != null && cand.length > 0 && sys.FileSystem.exists(cand))
			{
				sys.thread.Thread.create(function()
				{
					var img:lime.graphics.Image = OnlineCharPreviewUtil.decodeImageSafe(cand);
					if (img == null) return;
					OnlineManager.runOnMain(function()
					{
						if (!exists || !alive || _hubBlurBackdrop != null) return;
						try
						{
							var bmp = openfl.display.BitmapData.fromImage(img);
							if (bmp != null)
							{
								rebuildHubBlurBackdrop(bmp);
								bmp.dispose();
							}
						}
						catch (_:Dynamic) {}
					});
				});
				return;
			}
		}
		#end
	}

	function rebuildHubBlurBackdrop(srcBmp:openfl.display.BitmapData)
	{
		if (srcBmp == null || !srcBmp.readable || srcBmp.image == null || srcBmp.width <= 0 || srcBmp.height <= 0) return;
		try
		{
			var bw = 160;
			var bh = 90;
			var small = new openfl.display.BitmapData(bw, bh, false, 0xFF0A0E1A);
			var m = new openfl.geom.Matrix();
			var sc = Math.max(bw / srcBmp.width, bh / srcBmp.height);
			var tx = (bw - srcBmp.width * sc) * 0.5;
			var ty = (bh - srcBmp.height * sc) * 0.5;
			m.scale(sc, sc);
			m.translate(tx, ty);
			small.draw(srcBmp, m, null, null, null, true);
			var blurred = OnlineUiKit.fastSeparableFrostedBlur(small, 6, 3, 1.38);
			small.dispose();
			if (_hubBlurBackdrop != null) try { _hubBlurBackdrop.dispose(); } catch (_:Dynamic) {}
			_hubBlurBackdrop = blurred;
			refreshAllHubGlassSurfaces();
		}
		catch (_:Dynamic) {}
	}

	function refreshAllHubGlassSurfaces()
	{
		if (_hubBlurBackdrop == null) return;
		var prevOwned = _ownedHubGlassGfxs;
		_ownedHubGlassGfxs = [];
		for (c in _hubGlassCards)
		{
			if (c == null || c.spr == null || !c.spr.exists) continue;
			var bmp = OnlineUiKit.buildFrostedCardBitmap(_hubBlurBackdrop, c.x, c.y, c.w, c.h, c.r, c.tint, c.rim, c.rimW, c.sheen);
			var g = flixel.graphics.FlxGraphic.fromBitmapData(bmp, false, '__uli_hub_blur_${c.w}x${c.h}_${Std.int(c.x)}_${Std.int(c.y)}_${StringTools.hex(c.tint, 8)}_${Std.random(9999)}', false);
			if (Paths.isGraphicValid(g))
			{
				_ownedHubGlassGfxs.push(g);
				c.spr.loadGraphic(g);
				c.spr.antialiasing = true;
			}
			else if (g != null)
			{
				try { Paths.destroyGraphic(g); } catch (_:Dynamic) {}
			}
		}
		for (b in _hubGlassBtns)
		{
			if (b == null || b.btn == null || !b.btn.exists) continue;
			var nBmp = OnlineUiKit.buildFrostedCardBitmap(_hubBlurBackdrop, b.btn.x, b.btn.y, b.btn.btnW, b.btn.btnH, b.r, b.fill, b.rim, 1.05, 0.12);
			var hBmp = OnlineUiKit.buildFrostedCardBitmap(_hubBlurBackdrop, b.btn.x, b.btn.y, b.btn.btnW, b.btn.btnH, b.r, b.hov, b.hRim, 1.15, 0.18);
			var nGfx = flixel.graphics.FlxGraphic.fromBitmapData(nBmp, false, '__uli_hbtn_n_${b.btn.btnW}x${b.btn.btnH}_${Std.int(b.btn.x)}_${Std.int(b.btn.y)}_${Std.random(9999)}', false);
			var hGfx = flixel.graphics.FlxGraphic.fromBitmapData(hBmp, false, '__uli_hbtn_h_${b.btn.btnW}x${b.btn.btnH}_${Std.int(b.btn.x)}_${Std.int(b.btn.y)}_${Std.random(9999)}', false);
			if (nGfx != null) _ownedHubGlassGfxs.push(nGfx);
			if (hGfx != null) _ownedHubGlassGfxs.push(hGfx);
			b.btn.setGameGraphics(nGfx, hGfx, b.txt, false);
		}
		destroyOwnedHubGlassGfxs(prevOwned);
		_lastRoomListSig = '';
		rebuildUnifiedRoomList();
	}

	static function makeHubGlassGraphic(w:Int, h:Int, radius:Float, fillCol:Int, rimCol:Int, rimW:Float = 1.0, sheen:Float = 0.11, ?blurBg:openfl.display.BitmapData = null, bx:Float = 0, by:Float = 0, ?trackOut:Array<flixel.graphics.FlxGraphic> = null):flixel.graphics.FlxGraphic
	{
		var hasBlur = (blurBg != null && blurBg.width > 0 && blurBg.height > 0);
		if (!hasBlur)
		{
			var key = '__uli_hub_glass_v1_${w}x${h}_${radius}_${StringTools.hex(fillCol, 8)}_${StringTools.hex(rimCol, 8)}';
			var cached = FlxG.bitmap.get(key);
			if (cached != null && Paths.isGraphicValid(cached)) return cached;
			var bmp = OnlineUiKit.buildFrostedCardBitmap(null, 0, 0, w, h, radius, fillCol, rimCol, rimW, sheen);
			return @:privateAccess OnlineUiKit.storeGraphic(key, bmp);
		}
		var bmp = OnlineUiKit.buildFrostedCardBitmap(blurBg, bx, by, w, h, radius, fillCol, rimCol, rimW, sheen);
		var g = flixel.graphics.FlxGraphic.fromBitmapData(bmp, false, '__uli_hbg_${w}x${h}_${Std.int(bx)}_${Std.int(by)}_${StringTools.hex(fillCol, 8)}_${Std.random(9999)}', false);
		if (trackOut != null && g != null) trackOut.push(g);
		return g;
	}

	function styleHubGlassBtn(btn:MiuixButton, fillCol:Int, hoverCol:Int, rimCol:Int, hoverRimCol:Int, txtCol:Int, radius:Float = 14):MiuixButton
	{
		if (btn == null) return null;
		btn.radius = radius;
		var nGfx = makeHubGlassGraphic(btn.btnW, btn.btnH, radius, fillCol, rimCol, 1.05, 0.12, _hubBlurBackdrop, btn.x, btn.y, _ownedHubGlassGfxs);
		var hGfx = makeHubGlassGraphic(btn.btnW, btn.btnH, radius, hoverCol, hoverRimCol, 1.15, 0.18, _hubBlurBackdrop, btn.x, btn.y, _ownedHubGlassGfxs);
		btn.setGameGraphics(nGfx, hGfx, txtCol, false);
		_hubGlassBtns.push({btn: btn, r: radius, fill: fillCol, hov: hoverCol, rim: rimCol, hRim: hoverRimCol, txt: txtCol});
		return btn;
	}

	function makeHubGlassCard(x:Float, y:Float, w:Int, h:Int, radius:Float, fillCol:Int, rimCol:Int, rimW:Float = 1.0, sheen:Float = 0.10, trackForRefresh:Bool = true, ?trackOut:Array<flixel.graphics.FlxGraphic> = null):FlxSprite
	{
		var targetTrack = (trackOut != null) ? trackOut : _ownedHubGlassGfxs;
		var sp = new FlxSprite(x, y).loadGraphic(makeHubGlassGraphic(w, h, radius, fillCol, rimCol, rimW, sheen, _hubBlurBackdrop, x, y, targetTrack));
		sp.antialiasing = true;
		sp.active = false;
		sp.scrollFactor.set();
		sp.cameras = [camUI];
		if (trackForRefresh)
			_hubGlassCards.push({spr: sp, x: x, y: y, w: w, h: h, r: radius, tint: fillCol, rim: rimCol, rimW: rimW, sheen: sheen});
		return sp;
	}

	static function makeHubVectorIconGraphic(kind:String, sz:Int = 22, col:Int = 0xFFFFFFFF):flixel.graphics.FlxGraphic
	{
		var key = '__uli_hub_vec_${kind}_${sz}_${StringTools.hex(col & 0xFFFFFF, 6)}';
		var cached = FlxG.bitmap.get(key);
		if (cached != null && Paths.isGraphicValid(cached)) return cached;
		var sc = 2;
		var s = sz * sc;
		var bmp = new openfl.display.BitmapData(s, s, true, 0x00000000);
		var sh = new openfl.display.Shape();
		var g = sh.graphics;
		var cx = s * 0.5;
		var cy = s * 0.5;
		var rgb = col & 0xFFFFFF;
		if (kind == 'gear')
		{
			// Sleek rounded minimalist HyperOS gear
			g.lineStyle(3.0 * sc, rgb, 0.96, false, openfl.display.LineScaleMode.NORMAL, openfl.display.CapsStyle.ROUND);
			for (k in 0...8)
			{
				var a = k * Math.PI * 0.25;
				g.moveTo(cx + Math.cos(a) * (s * 0.26), cy + Math.sin(a) * (s * 0.26));
				g.lineTo(cx + Math.cos(a) * (s * 0.39), cy + Math.sin(a) * (s * 0.39));
			}
			g.lineStyle();
			g.beginFill(rgb, 0.96);
			g.drawCircle(cx, cy, s * 0.29);
			g.endFill();
			g.beginFill(0x000000, 1.0);
			g.drawCircle(cx, cy, s * 0.14);
			g.endFill();
			bmp.draw(sh, null, null, null, null, true);
			// Cut out center hole transparently
			var hole = new openfl.display.Shape();
			hole.graphics.beginFill(0xFFFFFFFF, 1.0);
			hole.graphics.drawCircle(cx, cy, s * 0.13);
			hole.graphics.endFill();
			bmp.draw(hole, null, null, openfl.display.BlendMode.ERASE, null, true);
		}
		else if (kind == 'user')
		{
			g.beginFill(rgb, 0.98);
			g.drawCircle(cx, cy - s * 0.16, s * 0.18);
			g.endFill();
			g.beginFill(rgb, 0.98);
			g.drawRoundRect(cx - s * 0.31, cy + s * 0.08, s * 0.62, s * 0.28, s * 0.28, s * 0.28);
			g.endFill();
			bmp.draw(sh, null, null, null, null, true);
		}
		else if (kind == 'bars')
		{
			var heights = [0.36, 0.56, 0.78, 1.0];
			for (i in 0...4)
			{
				var bx = (1.5 + i * 5.0) * sc;
				var bw = 3.2 * sc;
				var bh = (s * 0.68) * heights[i];
				g.beginFill(rgb, i < 4 ? 1.0 : 0.25);
				g.drawRoundRect(bx, s * 0.84 - bh, bw, bh, bw * 0.5, bw * 0.5);
				g.endFill();
			}
			bmp.draw(sh, null, null, null, null, true);
		}
		var out = new openfl.display.BitmapData(sz, sz, true, 0x00000000);
		var m = new openfl.geom.Matrix();
		m.scale(0.5, 0.5);
		out.draw(bmp, m, null, null, null, true);
		bmp.dispose();
		return @:privateAccess OnlineUiKit.storeGraphic(key, out);
	}

	static function makeHubRoomTagGraphic(w:Int, h:Int, fillCol:Int, rimCol:Int):flixel.graphics.FlxGraphic
	{
		var key = '__uli_hub_rtag_${w}x${h}_${StringTools.hex(fillCol, 8)}_${StringTools.hex(rimCol, 8)}';
		var cached = FlxG.bitmap.get(key);
		if (cached != null && Paths.isGraphicValid(cached)) return cached;
		var bmp = new openfl.display.BitmapData(w, h, true, 0x00000000);
		var sh = new openfl.display.Shape();
		var g = sh.graphics;
		g.beginFill(fillCol & 0xFFFFFF, ((fillCol >>> 24) & 0xFF) / 255.0);
		g.lineStyle(1.0, rimCol & 0xFFFFFF, ((rimCol >>> 24) & 0xFF) / 255.0);
		g.drawRoundRect(0.5, 0.5, w - 1, h - 1, h, h);
		g.endFill();
		bmp.draw(sh, null, null, null, null, true);
		return @:privateAccess OnlineUiKit.storeGraphic(key, bmp);
	}

	function makeHubText(x:Float, y:Float, w:Float, str:String, sz:Int, col:Int, bold:Bool = false, ?align:flixel.text.FlxText.FlxTextAlign):FlxText
	{
		var t = new FlxText(x, y, w, str, sz);
		t.setFormat(Paths.font(bold ? 'loadScreenBold.ttf' : 'loadScreen.ttf'), sz, col, align != null ? align : LEFT);
		t.antialiasing = true;
		t.scrollFactor.set();
		t.cameras = [camUI];
		return t;
	}

	function buildTopHeader()
	{
		headerGroup = new FlxGroup();
		add(headerGroup);

		// keep comfortable breathing room for FPS/Memory text on both PC & Android
		var leftSafeX = Math.max(_ox + 44, 72);
		var backBtn = styleHubGlassBtn(new MiuixButton(leftSafeX, _oy + 8, 98, 40, tr('online_back_btn', '← Back'), function()
		{
			FlxG.sound.play(Paths.sound('cancelMenu'));
			PsychUIInputText.focusOn = null;
			if (curTab == 1)
				switchTab(0);
			else if (curTab == 2)
				switchTab(0);
			else
			{
				restoreFreakyMenuMusic();
				MainMenuState.purgeOnlineMemoryOnEnter = true;
				if (_lobbyMusicSoundCache != null)
				{
					try
					{
						@:privateAccess if (FlxG.sound.music == null || FlxG.sound.music._sound != _lobbyMusicSoundCache)
						{
							if (_lobbyMusicSoundCache.__buffer != null) Paths.disposeAudioBuffer(_lobbyMusicSoundCache.__buffer);
						}
					}
					catch (_:Dynamic) {}
					_lobbyMusicSoundCache = null;
				}
				objects.Character.clearOnlineCharSfxCache();
				MusicBeatState.switchState(new MainMenuState());
			}
		}, 0xAE141926, 0xCC222B3F, 0xFFF2F6FF, 14, 13, camUI),
			0xAE141926, 0xCC222B3F, 0x46FFFFFF, 0x72FFFFFF, 0xFFF2F6FF, 14);
		headerGroup.add(backBtn);

		var titleOnline = makeHubText(leftSafeX + 114, _oy + 12, 220, tr('online_hub_title', 'Online Hub'), 24, 0xFFF6F8FF, true, LEFT);
		headerGroup.add(titleOnline);

		var titleSubX:Float = leftSafeX + 114 + Math.min(220, Math.max(152, titleOnline.textField.textWidth + 14));
		headerSubTxt = makeHubText(titleSubX, _oy + 19, 180, '', 13, 0xFF9AA7BD, true, LEFT);
		headerSubTxt.visible = false;
		headerGroup.add(headerSubTxt);

		// right header cluster: [Status pill] [Friends pill + badge] [Settings gear]
		var rightEdge:Float = _ox + _panelW;
		var gearW = 42;
		var gearX:Float = rightEdge - gearW;
		headerSettingsBtn = styleHubGlassBtn(new MiuixButton(gearX, _oy + 8, gearW, 40, '', function()
		{
			FlxG.sound.play(Paths.sound('scrollMenu'), 0.55);
			switchTab(curTab == 2 ? 0 : 2);
		}, 0xAE141926, 0xCC222B3F, 0xFFF2F6FF, 14, 12, camUI),
			0xAE141926, 0xCC222B3F, 0x46FFFFFF, 0x72FFFFFF, 0xFFF2F6FF, 14);
		headerGroup.add(headerSettingsBtn);
		var gearSpr = new FlxSprite(gearX + 10, _oy + 17).loadGraphic(makeHubVectorIconGraphic('gear', 22, 0xFFEAF2FF));
		gearSpr.antialiasing = true;
		gearSpr.scrollFactor.set();
		gearSpr.cameras = [camUI];
		headerGroup.add(gearSpr);

		var frW = 136;
		var frX:Float = gearX - 10 - frW;
		headerFriendsBtn = styleHubGlassBtn(new MiuixButton(frX, _oy + 8, frW, 40, '', openFriendsModal,
			0xCC277AF7, 0xE63E8BFF, 0xFFFFFFFF, 14, 13, camUI),
			0xCC277AF7, 0xE63E8BFF, 0x8093C5FD, 0xAA93C5FD, 0xFFFFFFFF, 14);
		headerGroup.add(headerFriendsBtn);
		var usrSpr = new FlxSprite(frX + 13, _oy + 18).loadGraphic(makeHubVectorIconGraphic('user', 20, 0xFFFFFFFF));
		usrSpr.antialiasing = true;
		usrSpr.scrollFactor.set();
		usrSpr.cameras = [camUI];
		headerGroup.add(usrSpr);
		headerGroup.add(makeHubText(frX + 40, _oy + 18, 68, tr('online_friends_title', 'Friends'), 13, 0xFFFFFFFF, true, LEFT));

		headerFriendsBadgeBg = MiuixUI.makeRoundedSprite(frX + frW - 26, _oy + 18, 20, 20, OnlineUiKit.ACCENT_GREEN, 10, 0, 0, camUI);
		headerFriendsBadgeBg.visible = false;
		headerGroup.add(headerFriendsBadgeBg);
		headerFriendsBadgeTxt = makeHubText(frX + frW - 26, _oy + 21, 20, '0', 10, 0xFFFFFFFF, true, CENTER);
		headerFriendsBadgeTxt.visible = false;
		headerGroup.add(headerFriendsBadgeTxt);

		var dlW = 112;
		var dlX:Float = frX - 10 - dlW;
		var headerModsBtn = styleHubGlassBtn(new MiuixButton(dlX, _oy + 8, dlW, 40, tr('online_mods_btn', 'Mods'), function()
		{
			PsychUIInputText.focusOn = null;
			FlxG.sound.play(Paths.sound('scrollMenu'), 0.55);
			MusicBeatState.switchState(new online.states.GameBananaBrowserState(true));
		}, 0xB0141926, 0xD0222B3F, 0xFF7DD3FC, 14, 13, camUI),
			0xB0141926, 0xD0222B3F, 0x6038BDF8, 0xA87DD3FC, 0xFF7DD3FC, 14);
		headerGroup.add(headerModsBtn);

		var pillW = 192;
		var pillX:Float = dlX - 12 - pillW;
		headerGroup.add(makeHubGlassCard(pillX, _oy + 10, pillW, 36, 18, 0xA6121723, 0x3CFFFFFF, 1.0, 0.08));

		var lbW = 148;
		var lbX:Float = pillX - 12 - lbW;
		_baseLbX = lbX;
		_headerLbGroup = new FlxGroup();
		headerGroup.add(_headerLbGroup);
		var headerLbBtn = styleHubGlassBtn(new MiuixButton(lbX, _oy + 8, lbW, 40, '', function()
		{
			PsychUIInputText.focusOn = null;
			FlxG.sound.play(Paths.sound('scrollMenu'), 0.55);
			openSubState(new online.substates.OnlineLeaderboardSubState());
		}, 0xB0141926, 0xD0222B3F, 0xFFFCD34D, 14, 13, camUI),
			0xB0141926, 0xD0222B3F, 0x60F59E0B, 0xA8FCD34D, 0xFFFCD34D, 14);
		_headerLbGroup.add(headerLbBtn);
		var lbSpr = new FlxSprite(lbX + 13, _oy + 19).loadGraphic(makeHubVectorIconGraphic('bars', 18, 0xFFFCD34D));
		lbSpr.antialiasing = true;
		lbSpr.scrollFactor.set();
		lbSpr.cameras = [camUI];
		_headerLbGroup.add(lbSpr);
		_headerLbGroup.add(makeHubText(lbX + 38, _oy + 18, lbW - 46, tr('leaderboard_title', 'Leaderboard'), 13, 0xFFFDE68A, true, LEFT));

		var globeW = 40;
		var globeX:Float = lbX - 10 - globeW;
		_baseGlobeX = globeX;
		_headerGlobeGroup = new FlxGroup();
		headerGroup.add(_headerGlobeGroup);
		var headerGlobeBtn = styleHubGlassBtn(new MiuixButton(globeX, _oy + 8, globeW, 40, '', function()
		{
			PsychUIInputText.focusOn = null;
			FlxG.sound.play(Paths.sound('scrollMenu'), 0.55);
			MusicBeatState.switchState(new online.states.OnlineHubState());
		}, 0xB0141926, 0xD0222B3F, 0xFF7DD3FC, 14, 12, camUI),
			0xB0141926, 0xD0222B3F, 0x6638BDF8, 0xAA7DD3FC, 0xFF7DD3FC, 14);
		_headerGlobeGroup.add(headerGlobeBtn);
		var globeSpr = new FlxSprite(globeX + 8, _oy + 16).loadGraphic(online.states.OnlineHubState.makeGlobeIconGraphic(24));
		globeSpr.antialiasing = true;
		globeSpr.scrollFactor.set();
		globeSpr.cameras = [camUI];
		_headerGlobeGroup.add(globeSpr);

		_lobbySlotAnchorX = globeX - 12;
		_lobbySlotGroup = new FlxGroup();
		headerGroup.add(_lobbySlotGroup);
		_serverMenuBtnsGroup = new FlxGroup();
		headerGroup.add(_serverMenuBtnsGroup);

		statusDot = OnlineUiKit.makeDot(pillX + 14, _oy + 24, 8, OnlineUiKit.ACCENT_AMBER, camUI);
		statusDot.active = true;
		headerGroup.add(statusDot);

		statusLabel = makeHubText(pillX + 28, _oy + 19, pillW - 36, tr('online_connecting', 'Connecting...'), 12, OnlineUiKit.ACCENT_GREEN_TXT, true, LEFT);
		headerGroup.add(statusLabel);
	}

	function refreshLobbySlotButton()
	{
		if (_headerLbGroup != null)
		{
			var showLb = OnlineManager.isLanMode || online.OnlineServerInfo.shouldShowLeaderboard();
			_headerLbGroup.visible = _headerLbGroup.active = showLb;
		}
		if (_headerGlobeGroup != null)
		{
			var showHub = OnlineManager.isLanMode || online.OnlineServerInfo.shouldShowHub();
			_headerGlobeGroup.visible = _headerGlobeGroup.active = showHub;
			_lobbySlotAnchorX = showHub ? (_baseGlobeX - 12) : (_baseLbX - 10);
		}
		if (_serverMenuBtnsGroup != null)
		{
			clearGroupDestroy(_serverMenuBtnsGroup);
			if (!OnlineManager.isLanMode)
			{
				for (lb in online.OnlineServerInfo.getMenuLayoutButtons())
				{
					var capBtn = lb.btn;
					var bgCol:Int = (online.OnlineServerInfo.parseAccentColor(lb.bgHex) != null) ? online.OnlineServerInfo.parseAccentColor(lb.bgHex) : 0xD8141926;
					var fgCol:Int = (online.OnlineServerInfo.parseAccentColor(lb.fgHex) != null) ? online.OnlineServerInfo.parseAccentColor(lb.fgHex) : 0xFFE2E8F0;
					var hovCol:Int = 0xFF222B3F;
					var uiBtn = styleHubGlassBtn(new MiuixButton(lb.x, lb.y, lb.w, lb.h, capBtn.label, function()
					{
						PsychUIInputText.focusOn = null;
						FlxG.sound.play(Paths.sound('scrollMenu'), 0.55);
						online.OnlineServerInfo.executeButton(capBtn, function(msg:String) {
							OnlineGlobalBanner.show(msg, false);
						}, null, null, openSubState);
					}, bgCol, hovCol, fgCol, 12, 12, camUI), bgCol, hovCol, 0x55FFFFFF, 0x99FFFFFF, fgCol, 12);
					_serverMenuBtnsGroup.add(uiBtn);
				}
			}
		}
		if (_lobbySlotGroup == null) return;
		clearGroupDestroy(_lobbySlotGroup);
		if (OnlineManager.isLanMode) return;
		var infoSlot = (online.OnlineServerInfo.current != null) ? online.OnlineServerInfo.current.lobbySlot : null;
		var extSlot = (OnlineManager.isLoggedIn() && online.OnlineServerExt.srvSlot != null && online.OnlineServerExt.srvSlot.id != null)
			? online.OnlineServerExt.srvSlot : null;
		var lbl:String = '';
		var onClick:Void->Void = null;
		if (infoSlot != null)
		{
			lbl = infoSlot.label;
			onClick = function()
			{
				PsychUIInputText.focusOn = null;
				FlxG.sound.play(Paths.sound('scrollMenu'), 0.55);
				if (infoSlot.action == 'uiView')
				{
					openSubState(new online.substates.OnlineServerViewSubState(infoSlot.target != null ? infoSlot.target : ''));
				}
				else
				{
					online.OnlineServerInfo.executeButton(infoSlot, function(msg:String) {
						OnlineGlobalBanner.show(msg, false);
					}, null, null, openSubState);
				}
			};
		}
		else if (extSlot != null)
		{
			lbl = (extSlot.btnLabel != null && Std.string(extSlot.btnLabel).trim().length > 0) ? Std.string(extSlot.btnLabel) : extSlot.label;
			onClick = function()
			{
				PsychUIInputText.focusOn = null;
				FlxG.sound.play(Paths.sound('scrollMenu'), 0.55);
				openSubState(new online.substates.OnlineServerViewSubState());
			};
		}
		if (lbl.length == 0 || onClick == null) return;
		var slotW:Int = Std.int(Math.max(108, Math.min(180, lbl.length * 9 + 28)));
		var slotBtn = styleHubGlassBtn(new MiuixButton(_lobbySlotAnchorX - slotW, _oy + 8, slotW, 40, lbl, onClick,
			0xB0141926, 0xD0222B3F, 0xFFE2E8F0, 14, 12, camUI),
			0xB0141926, 0xD0222B3F, 0x55FFFFFF, 0x99FFFFFF, 0xFFE2E8F0, 14);
		_lobbySlotGroup.add(slotBtn);
	}

	function openAccountModal()
	{
		PsychUIInputText.focusOn = null;
		FlxG.sound.play(Paths.sound('scrollMenu'), 0.6);
		openSubState(new OnlineAuthSubState(function()
		{
			if (!exists || !alive) return;
			_lastHubAvatarKey = '__DIRTY__';
			refreshAccountAndFriendsButtons();
			refreshConnectionStatus();
			_lastRoomListSig = '';
			rebuildUnifiedRoomList();
		}));
	}

	function openFriendsModal()
	{
		PsychUIInputText.focusOn = null;
		FlxG.sound.play(Paths.sound('scrollMenu'), 0.6);
		openSubState(new OnlineFriendsSubState(false, function()
		{
			if (!exists || !alive) return;
			refreshAccountAndFriendsButtons();
			_lastRoomListSig = '';
			rebuildUnifiedRoomList();
		}, openAccountModal));
	}

	function openCreateRoomModal()
	{
		FlxG.sound.play(Paths.sound('confirmMenu'), 0.6);
		_createIsLan = OnlineManager.isLanMode;
		switchTab(1);
	}

	static function pickAvatarColor(name:String):Int
	{
		var palette:Array<Int> = [0xFFEC4899, 0xFF3B82F6, 0xFF8B5CF6, 0xFF0EA5E9, 0xFF10B981, 0xFFF59E0B, 0xFFEF4444];
		var s:String = (name != null) ? name.trim().toLowerCase() : '';
		var h = 0;
		for (i in 0...s.length)
		{
			var ch:Null<Int> = s.charCodeAt(i);
			var code:Int = (ch != null) ? ch : 0;
			h = ((h * 31) + code) & 0x7FFFFFFF;
		}
		return palette[h % palette.length];
	}

	static function cleanDisplayName(raw:String):String
	{
		if (raw == null) return '';
		var s = raw.trim();
		while (s.startsWith('@') || s.startsWith('~')) s = s.substr(1).trim();
		return s;
	}

	function isFriendHost(hostName:String, ?roomId:String = null):Bool
	{
		if (OnlineManager.friends == null || OnlineManager.friends.length == 0) return false;
		var hLow = cleanDisplayName(hostName).toLowerCase();
		if (hLow.length == 0) return false;
		for (f in OnlineManager.friends)
		{
			if (f == null) continue;
			if (f.username != null && cleanDisplayName(f.username).toLowerCase() == hLow)
				return true;
		}
		return false;
	}

	function resolveHostAvatar(hostName:String, ?explicitHash:String = null):{bmp:openfl.display.BitmapData, tag:String}
	{
		var clean:String = cleanDisplayName(hostName);
		var low = clean.toLowerCase();
		if (low.length == 0) return {bmp: null, tag: ''};

		// own logged-in account (supports local instant preview + pending + approved)
		if (OnlineManager.isLoggedIn() && OnlineManager.account != null && cleanDisplayName(OnlineManager.account.username).toLowerCase() == low)
		{
			var localPrev = OnlineAvatarManager.getLocalPreview(OnlineManager.account.username);
			if (localPrev != null) return {bmp: localPrev, tag: 'local_${low}_${OnlineAvatarManager.version}'};
			var hPend:String = (OnlineManager.account.avatarPendingHash != null) ? OnlineManager.account.avatarPendingHash.trim() : '';
			var hPub:String = (OnlineManager.account.avatarHash != null) ? OnlineManager.account.avatarHash.trim() : '';
			if (hPend.length > 0)
			{
				var pb = OnlineAvatarManager.getBitmap(OnlineManager.account.username, hPend, true);
				if (pb != null) return {bmp: pb, tag: 'pend_${low}_$hPend'};
			}
			if (hPub.length > 0)
			{
				var ab = OnlineAvatarManager.getBitmap(OnlineManager.account.username, hPub, false);
				if (ab != null) return {bmp: ab, tag: 'pub_${low}_$hPub'};
			}
		}

		// explicit hash provided on room summary
		var hash:String = (explicitHash != null) ? explicitHash.trim() : '';

		// fallback: match against friends list (already carries approved avatarHash)
		if (hash.length == 0 && OnlineManager.friends != null)
		{
			for (f in OnlineManager.friends)
			{
				if (f != null && f.username != null && cleanDisplayName(f.username).toLowerCase() == low)
				{
					if (f.avatarHash != null && f.avatarHash.trim().length > 0)
						hash = f.avatarHash.trim();
					break;
				}
			}
		}

		if (hash.length > 0)
		{
			var bmp = OnlineAvatarManager.getBitmap(clean, hash, false);
			if (bmp != null)
				return {bmp: bmp, tag: 'pub_${low}_$hash'};
		}
		return {bmp: null, tag: ''};
	}

	function refreshHubGlobalRank()
	{
		if (hubRankTxt == null) return;
		if (!OnlineManager.isLoggedIn())
		{
			_hubRankFetchedFor = '';
			hubRankTxt.text = '';
			return;
		}
		var meName = OnlineManager.getNickname().trim();
		var meLow = meName.toLowerCase();
		if (meLow.length == 0 || meLow == _hubRankFetchedFor) return;
		_hubRankFetchedFor = meLow;
		online.competitive.CompetitiveClient.fetchTopPlayersAsync(1, 'all', function(res:Dynamic, err:String) {
			if (hubRankTxt == null || !hubRankTxt.exists || err != null || res == null || !Std.isOfType(res.players, Array)) return;
			var list:Array<Dynamic> = cast res.players;
			for (i in 0...list.length)
			{
				var pl = list[i];
				if (pl != null && pl.player != null && Std.string(pl.player).toLowerCase() == meLow)
				{
					var ord = online.competitive.CompetitiveClient.formatOrdinalRank(i + 1);
					var fp = pl.points != null ? Std.int(Math.floor(Std.parseFloat(Std.string(pl.points)))) : 0;
					hubRankTxt.text = '$ord  ·  $fp FP';
					return;
				}
			}
			hubRankTxt.text = 'Unranked  ·  0 FP';
		});
	}

	function rebuildHubProfileAvatar(?force:Bool = false)
	{
		if (hubAvatarGroup == null) return;
		var logged:Bool = OnlineManager.isLoggedIn() && OnlineManager.account != null;
		var uname:String = logged ? OnlineManager.account.username : OnlineManager.getNickname();
		var resolved = logged ? resolveHostAvatar(uname, OnlineManager.account.avatarHash) : {bmp: null, tag: ''};
		var key = (logged ? 'in:' : 'g:') + uname + ':' + resolved.tag + ':' + OnlineAvatarManager.version;
		if (!force && key == _lastHubAvatarKey && hubAvatarGroup.length > 0)
			return;
		_lastHubAvatarKey = key;

		hubAvatarGroup.clear();
		if (resolved.bmp != null)
		{
			hubAvatarGroup.add(OnlineAvatarManager.makeSquirclePhotoSprite(_hubAvatarCx, _hubAvatarCy, 54, resolved.bmp, resolved.tag, 0xFFFFFFFF, OnlineUiKit.BG_CARD, camUI));
		}
		else
		{
			var bgCol:Int = pickAvatarColor(uname);
			hubAvatarGroup.add(OnlineAvatarManager.makeSquircleFrame(_hubAvatarCx, _hubAvatarCy, 54, 0xFFFFFFFF, bgCol, camUI));
			var letter:String = cleanDisplayName(uname).length > 0 ? cleanDisplayName(uname).charAt(0).toUpperCase() : '?';
			hubAvatarGroup.add(MiuixUI.makeText(_hubAvatarCx - 27, _hubAvatarCy - 14, 54, letter, 22, 0xFFFFFFFF, true, CENTER, camUI));
		}
	}

	function refreshAccountAndFriendsButtons()
	{
		var nick:String = OnlineManager.getNickname();
		if (settingsAccTitleTxt != null && settingsAccSubTxt != null)
		{
			if (OnlineManager.isLoggedIn() && OnlineManager.account != null)
			{
				settingsAccTitleTxt.text = '@' + OnlineManager.account.username + ' (' + tr('online_signed_in_short', 'Signed in') + ')';
				settingsAccSubTxt.text = '${OnlineManager.account.wins} wins | ${OnlineManager.account.matches} matches';
				settingsAccSubTxt.color = OnlineUiKit.ACCENT_GREEN_TXT;
			}
			else
			{
				settingsAccTitleTxt.text = tr('online_account_title', 'Uli Account');
				settingsAccSubTxt.text = tr('online_account_strip_sub', 'Sign in for stats and friends');
				settingsAccSubTxt.color = OnlineUiKit.TXT_MUTED;
			}
		}
		var targetUser = OnlineManager.isLoggedIn() ? ('@' + nick) : nick;
		if (hubUserTxt != null && hubUserTxt.text != targetUser)
			hubUserTxt.text = targetUser;
		refreshHubGlobalRank();
		rebuildHubProfileAvatar();

		var reqs:Int = OnlineManager.incomingRequests != null ? OnlineManager.incomingRequests.length : 0;
		var onlineCount = 0;
		if (OnlineManager.friends != null)
			for (f in OnlineManager.friends)
				if (f != null && f.status != 'offline') onlineCount++;
		var badgeNum:Int = reqs > 0 ? reqs : onlineCount;
		var bStr:String = badgeNum > 0 ? Std.string(badgeNum) : '';

		if (headerFriendsBadgeBg != null && headerFriendsBadgeTxt != null)
		{
			headerFriendsBadgeBg.visible = badgeNum > 0;
			headerFriendsBadgeTxt.visible = badgeNum > 0;
			if (badgeNum > 0 && headerFriendsBadgeTxt.text != bStr) headerFriendsBadgeTxt.text = bStr;
		}
		if (nickField != null && OnlineManager.isLoggedIn() && OnlineManager.account != null)
		{
			if (nickField.text != OnlineManager.account.username)
				nickField.text = OnlineManager.account.username;
		}
	}

	var inviteBannerAvatarGrp:FlxGroup;
	var inviteBannerSubTxt:FlxText;

	function buildInviteBanner()
	{
		inviteBannerGroup = new FlxGroup();
		add(inviteBannerGroup);

		var bw = Std.int(Math.min(_panelW, 864));
		var bh = 72;
		var bx:Float = Math.floor(_ox + (_panelW - bw) * 0.5);
		var by:Float = FlxG.height - 92;

		// Concept A: floating frosted-glass bar
		inviteBannerGroup.add(makeHubGlassCard(bx, by, bw, bh, 20, 0xCC121826, 0x4AFFFFFF, 1.15, 0.12, false));

		inviteBannerAvatarGrp = new FlxGroup();
		inviteBannerGroup.add(inviteBannerAvatarGrp);

		inviteBannerTxt = makeHubText(bx + 74, by + 15, bw - 404, '', 14, 0xFFF6F8FF, true, LEFT);
		inviteBannerGroup.add(inviteBannerTxt);
		inviteBannerSubTxt = makeHubText(bx + 74, by + 39, bw - 404, '', 12, 0xFFB0BED6, false, LEFT);
		inviteBannerGroup.add(inviteBannerSubTxt);

		var acceptInvBtn = styleHubGlassBtn(new MiuixButton(bx + bw - 314, by + 17, 100, 38, tr('online_accept_btn', 'Accept'), function()
		{
			var inv = OnlineManager.pendingInvite;
			OnlineManager.clearPendingInvite();
			refreshInviteBanner();
			if (inv != null && inv.roomId != null && inv.roomId.length > 0)
			{
				if (OnlineManager.needsCustomNickname()) { maybePromptRequiredNickname(null); return; }
				FlxG.sound.play(Paths.sound('confirmMenu'), 0.65);
				OnlineManager.joinRoom(inv.roomId, inv.password != null ? inv.password : '');
			}
		}, 0xD822C55E, 0xE834D399, 0xFFFFFFFF, 13, 12, camUI), 0xD822C55E, 0xE834D399, 0x9986EFAC, 0xCCB9FBC0, 0xFFFFFFFF, 13);
		inviteBannerGroup.add(acceptInvBtn);

		var dismissInvBtn = styleHubGlassBtn(new MiuixButton(bx + bw - 204, by + 17, 88, 38, tr('online_decline_btn', 'Decline'), function()
		{
			OnlineManager.clearPendingInvite();
			refreshInviteBanner();
		}, 0x20FFFFFF, 0x36FFFFFF, 0xFFE2E8F0, 13, 12, camUI), 0x20FFFFFF, 0x36FFFFFF, 0x42FFFFFF, 0x6AFFFFFF, 0xFFE2E8F0, 13);
		inviteBannerGroup.add(dismissInvBtn);

		var silenceInvBtn = styleHubGlassBtn(new MiuixButton(bx + bw - 106, by + 17, 92, 38, tr('online_decline_5m_btn', 'Mute 5m'), function()
		{
			OnlineManager.silenceAllInvitesForMinutes(5.0);
			refreshInviteBanner();
		}, 0x3EEF4444, 0x5CEF4444, 0xFFFCA5A5, 13, 11, camUI), 0x3EEF4444, 0x5CEF4444, 0x82F87171, 0xBBFCA5A5, 0xFFFECACA, 13);
		inviteBannerGroup.add(silenceInvBtn);

		inviteBannerGroup.visible = false;
		inviteBannerGroup.active = false;
	}

	function refreshInviteBanner()
	{
		var inv = OnlineManager.pendingInvite;
		var show:Bool = (inv != null && inv.roomId != null && inv.roomId.length > 0 && !OnlineManager.areInvitesSilenced());
		if (show && inviteBannerGroup == null)
			buildInviteBanner();
		if (inviteBannerGroup == null) return;
		inviteBannerGroup.visible = show;
		inviteBannerGroup.active = show;
		if (show && inviteBannerTxt != null)
		{
			var bw = Std.int(Math.min(_panelW, 864));
			var bx:Float = Math.floor(_ox + (_panelW - bw) * 0.5);
			var by:Float = FlxG.height - 92;
			var fromName:String = (inv.from != null && inv.from.trim().length > 0) ? inv.from.trim() : 'Player';
			var rLabel:String = (inv.roomName != null && inv.roomName.length > 0) ? inv.roomName : inv.roomId;
			inviteBannerTxt.text = tr('online_invite_from', '@{1} invited you', [fromName]);
			if (inviteBannerSubTxt != null)
				inviteBannerSubTxt.text = tr('online_invite_room_sub', 'Room: {1}', [rLabel]);
			if (inviteBannerAvatarGrp != null)
			{
				clearGroupDestroy(inviteBannerAvatarGrp);
				var avBg = OnlineAvatarManager.makeMiuixInitialBgSprite(bx + 37, by + 36, 46, fromName, camUI);
				inviteBannerAvatarGrp.add(avBg);
				var iniT = makeHubText(bx + 14, by + 22, 46, OnlineAvatarManager.extractMiuixInitial(fromName), 20, 0xFFFFFFFF, true, CENTER);
				inviteBannerAvatarGrp.add(iniT);
			}
		}
	}

	function buildHubTab()
	{
		tabHubGroup = new FlxGroup();
		add(tabHubGroup);
		_hubClickZones = [];

		// LEFT COLUMN: frosted Character showcase + unified profile & skin card
		var lx:Float = _ox + 12;
		var lw = 336;
		var cardY:Float = _oy + 468;
		var cardH = Std.int(Math.max(182, FlxG.height - cardY - 38));
		var pedY:Float = _oy + 76;
		var pedH:Int = Std.int(Math.max(200, (cardY - 14) - pedY));
		_hubCharCenterX = lx + lw * 0.5;
		_hubCharFloorY = cardY - 26;

		tabHubGroup.add(makeHubGlassCard(lx, pedY, lw, pedH, 24, 0x42101626, 0x2EFFFFFF, 1.0, 0.10));
		var ambOrb = OnlineUiKit.makeGlowOrb(lx + 18, pedY + pedH * 0.12, lw - 36, 0xFF3B82F6, 0.18, camUI);
		tabHubGroup.add(ambOrb);

		var shadowOrb = OnlineUiKit.makeGlowOrb(lx + 52, _hubCharFloorY - 20, lw - 104, 0xFF000000, 0.52, camUI);
		shadowOrb.scale.y = 0.22;
		shadowOrb.updateHitbox();
		shadowOrb.y = _hubCharFloorY - shadowOrb.height * 0.5;
		tabHubGroup.add(shadowOrb);

		hubCharGroup = new FlxGroup();
		tabHubGroup.add(hubCharGroup);
		rebuildHubCharacter(true);

		// invisible click zone over character to open Character studio directly
		_hubClickZones.push({
			x: lx + 16, y: pedY + 8, w: lw - 32, h: Std.int(Math.max(120, pedH - 16)),
			bg: null, normalCol: 0, hoverCol: 0, wasOver: false,
			onClick: openSkinPicker
		});

		// Miuix frosted-glass profile + skin card
		tabHubGroup.add(makeHubGlassCard(lx, cardY, lw, cardH, 24, 0x52101626, 0x30FFFFFF, 1.0, 0.10));

		// clickable inner profile strip blends into the card background
		var prX:Float = lx + 14;
		var prY:Float = cardY + 14;
		var prW:Int = lw - 28;
		var prH = 76;
		var profBg = OnlineUiKit.makeGlassPanel(prX, prY, prW, prH, 0x00000000, 15, 0, 0.0, false, camUI);
		tabHubGroup.add(profBg);
		_hubClickZones.push({
			x: prX, y: prY, w: prW, h: prH,
			bg: profBg, normalCol: 0xFFFFFFFF, hoverCol: 0x22FFFFFF, wasOver: false,
			onClick: openAccountModal
		});

		_hubAvatarCx = prX + 37;
		_hubAvatarCy = prY + prH * 0.5;
		hubAvatarGroup = new FlxGroup();
		tabHubGroup.add(hubAvatarGroup);
		rebuildHubProfileAvatar(true);

		var initName:String = OnlineManager.isLoggedIn() ? ('@' + OnlineManager.getNickname()) : OnlineManager.getNickname();
		hubUserTxt = makeHubText(prX + 74, prY + 9, prW - 102, initName, 17, 0xFFF6F9FF, true, LEFT);
		tabHubGroup.add(hubUserTxt);

		var skInit:String = OnlineManager.getSkin();
		hubSkinTxt = makeHubText(prX + 74, prY + 34, prW - 102, formatSkinDisplay(skInit), 12, 0xFF7CB8FF, true, LEFT);
		tabHubGroup.add(hubSkinTxt);

		hubRankTxt = makeHubText(prX + 74, prY + 53, prW - 102, '', 11, 0xFFFACC15, true, LEFT);
		tabHubGroup.add(hubRankTxt);
		refreshHubGlobalRank();

		tabHubGroup.add(makeHubText(prX + prW - 26, prY + 23, 20, '›', 22, 0xFF9AA7BD, true, CENTER));

		// luminous frosted-blue Change Skin button
		var chSkinBtn = styleHubGlassBtn(new MiuixButton(lx + 14, cardY + 114, lw - 28, 46, tr('online_change_skin_short', 'Change Skin'), openSkinPicker,
			0xD4277AF7, 0xEB3E8BFF, 0xFFFFFFFF, 15, 14, camUI),
			0xD4277AF7, 0xEB3E8BFF, 0x8893C5FD, 0xA8BFDBFE, 0xFFFFFFFF, 15);
		tabHubGroup.add(chSkinBtn);

		// RIGHT COLUMN: [+ create room] + [Code] action bar + live open rooms
		var rx:Float = lx + lw + 26;
		var rw:Int = _panelW - lw - 38;
		var barY:Float = _oy + 76;
		var barH = 54;

		// luminous frosted-green [+ create room] button
		var createBtnW = 250;
		var createCta = styleHubGlassBtn(new MiuixButton(rx, barY, createBtnW, barH, '+  ' + tr('online_hub_create', 'Create Room'), openCreateRoomModal,
			0xD416A34A, 0xEB22C55E, 0xFFFFFFFF, 16, 15, camUI),
			0xD416A34A, 0xEB22C55E, 0x8086EFAC, 0xA8BBF7D0, 0xFFFFFFFF, 16);
		tabHubGroup.add(createCta);

		var codeX:Float = rx + createBtnW + 14;
		var codeW:Int = rw - createBtnW - 14;
		tabHubGroup.add(makeHubGlassCard(codeX, barY, codeW, barH, 16, 0x4A0E1422, 0x30FFFFFF, 1.0, 0.08));
		tabHubGroup.add(makeHubText(codeX + 16, barY + 19, 48, tr('online_hub_code_short', 'CODE'), 11, 0xFF9AA7BD, true, LEFT));

		hubCodeField = OnlineUiKit.themeInput(new MiuixInputField(codeX + 66, barY + 8, codeW - 160, 38, '', tr('online_code_or_ip_ph', 'Enter room code or Local IP...'), 13, camUI));
		hubCodeField.showBackground = false;
		hubCodeField.maxLength = 32;
		hubCodeField.onSubmit = triggerDirectJoin;
		tabHubGroup.add(hubCodeField);

		var codeJoinBtn = styleHubGlassBtn(new MiuixButton(codeX + codeW - 86, barY + 8, 76, 38, tr('online_join_btn', 'Join'), triggerDirectJoin,
			0xCC277AF7, 0xE63E8BFF, 0xFFFFFFFF, 12, 13, camUI),
			0xCC277AF7, 0xE63E8BFF, 0x7A93C5FD, 0xA8BFDBFE, 0xFFFFFFFF, 12);
		tabHubGroup.add(codeJoinBtn);

		_roomsPanelX = rx;
		_roomsPanelY = barY + barH + 16;
		_roomsPanelW = rw;
		_roomsPanelH = Std.int(Math.max(360, FlxG.height - _roomsPanelY - 38));
		var py:Float = _roomsPanelY;
		var ph:Int = _roomsPanelH;

		tabHubGroup.add(makeHubGlassCard(rx, py, rw, ph, 24, 0x400E1422, 0x2EFFFFFF, 1.0, 0.08));
		tabHubGroup.add(makeHubText(rx + 22, py + 16, 190, tr('online_open_rooms_title', 'Open Rooms'), 20, 0xFFF4F7FC, true, LEFT));

		roomsFilterSeg = new MiuixSegmented(rx + 206, py + 13, 294, 36, [
			tr('online_filter_all', 'All') + ' (0)',
			tr('online_friends_title', 'Friends') + ' (0)',
			tr('online_filter_wifi', 'Wi-Fi')
		], 0, function(idx:Int)
		{
			if (_tabSwitchLockFrames > 0) return;
			_roomFilterMode = idx;
			_roomScroll = 0;
			_lastRoomListSig = '';
			rebuildUnifiedRoomList();
		}, 12, camUI);
		roomsFilterSeg.setTheme(0x6E121622, 0xD4277AF7, 0x30FFFFFF, 0xFFFFFFFF, 0xFFB8C6DE);
		tabHubGroup.add(roomsFilterSeg);

		var refW = 104;
		var refX:Float = rx + rw - refW - 20;
		refreshListBtn = styleHubGlassBtn(new MiuixButton(refX, py + 13, refW, 36, '    ' + tr('online_refresh_btn', 'Refresh'), function()
		{
			FlxG.sound.play(Paths.sound('scrollMenu'));
			_cachedLanIp = LanDiscovery.getPrimaryLocalIp(true);
			#if sys
			LanDiscovery.sendProbeNow();
			_lanRooms = LanDiscovery.getDiscoveredRooms();
			#end
			refreshConnectionStatus();
			_lastRoomListSig = '';
			rebuildUnifiedRoomList();
			new flixel.util.FlxTimer().start(0.18, function(_)
			{
				if (!exists || !alive) return;
				#if sys
				_lanRooms = LanDiscovery.getDiscoveredRooms();
				#end
				refreshConnectionStatus();
				rebuildUnifiedRoomList();
			});

			if (OnlineManager.connected && !OnlineManager.isLanMode)
				OnlineManager.requestRoomList();
			else if (!OnlineManager.connecting)
			{
				_cloudAutoConnectSilent = true;
				OnlineManager.connectAuto(function()
				{
					if (!exists || !alive || OnlineManager.isLanMode) return;
					_cloudAutoConnectSilent = false;
					OnlineManager.requestRoomList();
				});
			}
		}, 0x22FFFFFF, 0x38FFFFFF, 0xFFE6EEFA, 12, 12, camUI),
			0x22FFFFFF, 0x38FFFFFF, 0x34FFFFFF, 0x62FFFFFF, 0xFFE6EEFA, 12);
		tabHubGroup.add(refreshListBtn);
		tabHubGroup.add(OnlineUiKit.makeCartoonIconSprite('refresh', refX + 19, py + 31, 18, camUI));

		tabHubGroup.add(OnlineUiKit.makeDivider(rx + 20, py + 60, rw - 40, 0x22FFFFFF, camUI));

		// dynamic room rows container
		roomsListGroup = new FlxGroup();
		tabHubGroup.add(roomsListGroup);

		// actionable empty state card (includes direct + create room button)
		roomsEmptyGroup = new FlxGroup();
		tabHubGroup.add(roomsEmptyGroup);
		var empW = 480;
		var empH = 164;
		var empX:Float = Math.floor(rx + (rw - empW) * 0.5);
		var empY:Float = Math.floor(py + 64 + (ph - 104 - empH) * 0.5);
		roomsEmptyGroup.add(makeHubGlassCard(empX, empY, empW, empH, 18, 0x16FFFFFF, 0x28FFFFFF, 1.0, 0.08));
		roomsEmptyTitle = makeHubText(empX + 20, empY + 24, empW - 40, tr('online_searching_rooms', 'Searching for Rooms...'), 17, 0xFFF4F7FC, true, CENTER);
		roomsEmptyGroup.add(roomsEmptyTitle);
		roomsEmptySub = makeHubText(empX + 24, empY + 54, empW - 48, tr('online_empty_no_rooms_sub', 'Create a room or enter a code above.'), 12, 0xFFAAB6CB, false, CENTER);
		roomsEmptyGroup.add(roomsEmptySub);
		var empCreateBtn = styleHubGlassBtn(new MiuixButton(empX + Math.floor((empW - 184) * 0.5), empY + 104, 184, 38, '+ ' + tr('online_hub_create', 'Create Room'), openCreateRoomModal,
			0xD416A34A, 0xEB22C55E, 0xFFFFFFFF, 14, 13, camUI),
			0xD416A34A, 0xEB22C55E, 0x8086EFAC, 0xA8BBF7D0, 0xFFFFFFFF, 14);
		roomsEmptyGroup.add(empCreateBtn);

		// pagination footer inside open rooms card (hidden unless paginated)
		var footY:Float = py + ph - 36;
		roomsFooterTxt = makeHubText(rx + 22, footY + 6, rw - 200, '', 11, 0xFF9AA7BD, false, LEFT);
		roomsFooterTxt.visible = false;
		tabHubGroup.add(roomsFooterTxt);

		roomsPrevBtn = styleHubGlassBtn(new MiuixButton(rx + rw - 166, footY - 2, 68, 28, tr('online_prev_btn', '< Prev'), function()
		{
			if (_roomScroll > 0) { _roomScroll--; rebuildUnifiedRoomList(); }
		}, 0x22FFFFFF, 0x38FFFFFF, 0xFFE6EEFA, 8, 11, camUI),
			0x22FFFFFF, 0x38FFFFFF, 0x30FFFFFF, 0x56FFFFFF, 0xFFE6EEFA, 8);
		roomsPrevBtn.visible = false;
		tabHubGroup.add(roomsPrevBtn);

		roomsNextBtn = styleHubGlassBtn(new MiuixButton(rx + rw - 90, footY - 2, 70, 28, tr('online_next_btn', 'Next >'), function()
		{
			_roomScroll++;
			rebuildUnifiedRoomList();
		}, 0x22FFFFFF, 0x38FFFFFF, 0xFFE6EEFA, 8, 11, camUI),
			0x22FFFFFF, 0x38FFFFFF, 0x30FFFFFF, 0x56FFFFFF, 0xFFE6EEFA, 8);
		roomsNextBtn.visible = false;
		tabHubGroup.add(roomsNextBtn);
	}

	static function applyScaledAnimOffset(ch:Character, g:OnlineCharPreviewUtil.GroundedCharResult)
	{
		if (ch == null || g == null) return;
		if (ch.isVSliceChar && !ch.isAnimateAtlas)
		{
			ch.offset.set(g.baseOffX, g.baseOffY);
			return;
		}
		var animName = ch.getAnimationName();
		var da = (animName != null) ? ch.animOffsets.get(animName) : null;
		var ax:Float = da != null ? da[0] : g.idleRawX;
		var ay:Float = da != null ? da[1] : g.idleRawY;
		ch.offset.set(
			g.baseOffX + (ax - g.idleRawX) * g.heightScale,
			g.baseOffY + (ay - g.idleRawY) * g.heightScale
		);
	}

	static function clearGroupDestroy(grp:FlxGroup)
	{
		if (grp == null) return;
		var membersCopy = grp.members.copy();
		grp.clear();
		for (m in membersCopy)
		{
			if (m != null)
				try { m.destroy(); } catch (_:Dynamic) {}
		}
	}

	var _hubOwnedKeys:Array<String> = [];

	function disposeHubOwnedKeys()
	{
		if (_hubOwnedKeys.length == 0) return;
		for (k in _hubOwnedKeys)
		{
			var g = Paths.currentTrackedAssets.get(k);
			if (g != null && !g.isDestroyed && g.useCount <= 0)
			{
				Paths.currentTrackedAssets.remove(k);
				Paths.localTrackedAssets.remove(k);
				try { Paths.destroyGraphic(g); } catch (_:Dynamic) {}
			}
		}
		_hubOwnedKeys = [];
	}

	function rebuildHubCharacter(?force:Bool = false)
	{
		if (hubCharGroup == null) return;
		var sk:String = OnlineManager.getSkin();
		if (sk == null) sk = '';
		sk = sk.trim();
		if (!force && sk == _lastHubSkin && _hubCharActor != null)
			return;
		_lastHubSkin = sk;
		var myGen:Int = ++_hubCharGen;

		clearGroupDestroy(hubCharGroup);
		_hubCharActor = null;
		_hubCharGrounded = null;
		disposeHubOwnedKeys();

		// skin graphic already pre-warmed (by MainMenuState or earlier visit) -> instant frame-1 character
		if (OnlineCharPreviewUtil.isSkinPreWarmed(sk))
		{
			finishSpawnHubCharacter(sk);
			return;
		}

		// instant blurred dark silhouette + animated spinner so opening online never freezes
		var ph = new OnlineCharPlaceholder(_hubCharCenterX, _hubCharFloorY, 288.0, OnlineUiKit.ACCENT_CYAN, camUI, 0.0);
		hubCharGroup.add(ph);

		#if sys
		var enabledModsSnap:Array<String> = #if MODS_ALLOWED backend.Mods.parseList().enabled.copy() #else [] #end;
		sys.thread.Thread.create(function()
		{
			var pre = OnlineCharPreviewUtil.preDecodeSkinImageOffThread(sk, enabledModsSnap);
			OnlineManager.runOnMain(function()
			{
				if (!exists || !alive || hubCharGroup == null || myGen != _hubCharGen) return;
				OnlineCharPreviewUtil.injectPreDecodedImage(pre, sk);
				finishSpawnHubCharacter(sk);
			});
		});
		#else
		finishSpawnHubCharacter(sk);
		#end
	}

	function finishSpawnHubCharacter(sk:String)
	{
		if (hubCharGroup == null) return;
		var preTracked:Map<String, Bool> = new Map();
		for (tk in Paths.currentTrackedAssets.keys()) preTracked.set(tk, true);
		var ch:Character = null;
		try
		{
			if (sk.length > 0)
				ch = OnlineCharPreviewUtil.spawnSkinCharacter(sk, true).char;
		}
		catch (_:Dynamic) {}

		if (ch == null)
		{
			var prevBypass = Paths.bypassMods;
			var prevMod = backend.Mods.currentModDirectory;
			var prevCache = backend.Mods.onlineModCacheRoot;
			var prevStrict = backend.Mods.onlineStrictCacheOnly;
			try
			{
				Paths.bypassMods = true;
				backend.Mods.currentModDirectory = '';
				backend.Mods.onlineModCacheRoot = '';
				backend.Mods.onlineStrictCacheOnly = false;
				ch = new Character(0, 0, 'bf', true);
			}
			catch (_:Dynamic) { ch = null; }
			Paths.bypassMods = prevBypass;
			backend.Mods.currentModDirectory = prevMod;
			backend.Mods.onlineModCacheRoot = prevCache;
			backend.Mods.onlineStrictCacheOnly = prevStrict;
		}
		if (ch == null) return;

		clearGroupDestroy(hubCharGroup);
		for (tk in Paths.currentTrackedAssets.keys())
		{
			if (!preTracked.exists(tk) && !_hubOwnedKeys.contains(tk))
				_hubOwnedKeys.push(tk);
		}
		// Boyfriend faces LEFT cleanly matching Concept A mockup
		try { ch.dance(); } catch (_:Dynamic) {}
		_hubCharGrounded = OnlineCharPreviewUtil.positionGrounded(ch, _hubCharCenterX, _hubCharFloorY, 306.0, 319.5, false);
		applyScaledAnimOffset(ch, _hubCharGrounded);
		ch.scrollFactor.set();
		ch.cameras = [camUI];
		ch.alpha = 0;
		_hubCharActor = ch;
		hubCharGroup.add(ch);
		FlxTween.tween(ch, {alpha: 1.0}, 0.22, {ease: FlxEase.quadOut});
		#if flxanimate
		var hubLip = states.stages.Sserafim.createStandaloneLipOverlay(ch, camUI, '');
		if (hubLip != null) hubCharGroup.add(hubLip);
		#end
	}

	function buildBottomToast()
	{
		var ty:Float = FlxG.height - 32;
		noticeBg = OnlineUiKit.makeGlassPanel(_ox + 160, ty, _panelW - 320, 24, 0xCC0D1424, 12, OnlineUiKit.BORDER_SUBTLE, 1.0, false, camUI);
		noticeBg.visible = (_initialNotice.length > 0);
		add(noticeBg);

		noticeLabel = MiuixUI.makeText(_ox + 170, ty + 4, _panelW - 340, _initialNotice, 12, OnlineUiKit.ACCENT_AMBER_TXT, true, CENTER, camUI);
		add(noticeLabel);
	}

	function copyLocalIpAction()
	{
		_cachedLanIp = LanDiscovery.getPrimaryLocalIp(true);
		Clipboard.text = _cachedLanIp;
		refreshConnectionStatus();
		showNotice('Copied Local IP: $_cachedLanIp', OnlineUiKit.ACCENT_GREEN_TXT);
	}

	#if windows
	function syncFirewallButtons()
	{
		if (firewallAllowBtn == null) return;
		if (_fwAllowed)
		{
			firewallAllowBtn.setText('Firewall OK');
			OnlineUiKit.styleMiuixSuccess(firewallAllowBtn, 10);
		}
		else
		{
			firewallAllowBtn.setText('Allow Firewall');
			OnlineUiKit.styleModernButton(firewallAllowBtn, OnlineUiKit.ACCENT_AMBER, 0xFFFFB24A, 0, 0xFFFFFFFF, 10);
		}
	}

	function triggerFirewallAllow()
	{
		if (firewallAllowBtn != null) { firewallAllowBtn.enabled = false; firewallAllowBtn.setText('Opening UAC...'); }
		showNotice('Approve the Windows Firewall prompt so phones & PCs can join your LAN rooms...', OnlineUiKit.ACCENT_AMBER_TXT);
		LanDiscovery.requestWindowsLanFirewallAllowAsync(function(ok:Bool)
		{
			if (!exists || !alive) return;
			_fwAllowed = ok;
			if (firewallAllowBtn != null) firewallAllowBtn.enabled = true;
			syncFirewallButtons();
			if (ok)
				showNotice('Windows Firewall rule added! Devices on your Wi-Fi can now join.', OnlineUiKit.ACCENT_GREEN_TXT);
			else
				showNotice('Windows Firewall prompt was cancelled or failed.', OnlineUiKit.ACCENT_RED_TXT);
		});
	}
	#end

	static function looksLikeLanTarget(raw:String):Bool
	{
		if (raw == null) return false;
		var s = raw.trim().toLowerCase();
		if (s.length == 0) return false;
		if (s.startsWith('ws://') || s == 'localhost' || s.startsWith('localhost:')) return true;
		return s.indexOf('.') >= 0 || s.indexOf(':') >= 0;
	}

	function triggerDirectJoin()
	{
		PsychUIInputText.focusOn = null;
		var target:String = hubCodeField != null ? hubCodeField.text.trim() : '';
		if (target.length == 0)
		{
			showNotice(tr('online_enter_code_first', 'Enter a Room Code or Local IP first.'), OnlineUiKit.ACCENT_AMBER_TXT);
			return;
		}
		if (OnlineManager.needsCustomNickname()) { maybePromptRequiredNickname(null); return; }
		_cloudAutoConnectSilent = false;
		FlxG.sound.play(Paths.sound('confirmMenu'));
		if (looksLikeLanTarget(target))
		{
			_joiningLanAddr = target;
			showNotice('Connecting to LAN host $target...', OnlineUiKit.ACCENT_CYAN);
			OnlineManager.connectLanAndJoin(target, '', '');
			refreshConnectionStatus();
			rebuildUnifiedRoomList();
		}
		else
		{
			showNotice('Joining room ${target.toUpperCase()}...', OnlineUiKit.ACCENT_CYAN);
			OnlineManager.joinRoom(target.toUpperCase(), '');
			refreshConnectionStatus();
		}
	}

	function buildCreateTab()
	{
		if (_createTabBuilt) return;
		_createTabBuilt = true;
		if (tabCreateGroup == null)
		{
			tabCreateGroup = new FlxGroup();
			add(tabCreateGroup);
		}

		// fullscreen dim overlay over the unified hub (covers ultrawide / live window resizes)
		var modalDim = OnlineUiKit.makeModalBackdrop(OnlineUiKit.WINDOW_DIM, 1.0, camUI);
		tabCreateGroup.add(modalDim);

		tabCreateMainGroup = new FlxGroup();
		tabCreateGroup.add(tabCreateMainGroup);

		var mw = Std.int(Math.min(760, FlxG.width - 56));
		var mh = 534;
		var mx:Float = Math.floor((FlxG.width - mw) * 0.5);
		var my:Float = Math.floor((FlxG.height - mh) * 0.5);
		var padX = 28;
		var innerW:Int = mw - padX * 2;
		var colGap = 18;
		var colW = Std.int((innerW - colGap) * 0.5);
		var lx:Float = mx + padX;
		var rx:Float = lx + colW + colGap;
		_createModalRect = {x: mx, y: my, w: mw, h: mh};

		tabCreateMainGroup.add(makeHubGlassCard(mx, my, mw, mh, 24, 0xD2121622, 0x52FFFFFF, 1.2, 0.10));

		// header: create room + close (x)
		tabCreateMainGroup.add(makeHubText(lx, my + 20, innerW - 56, tr('online_tab_create', 'Create Room'), 22, 0xFFF6F9FF, true, LEFT));
		var closeModalBtn = styleHubGlassBtn(new MiuixButton(mx + mw - padX - 38, my + 16, 38, 38, '×', function()
		{
			if (_tabSwitchLockFrames > 0) return;
			FlxG.sound.play(Paths.sound('cancelMenu'), 0.55);
			switchTab(0);
		}, 0x22FFFFFF, 0x38FFFFFF, 0xFFE8EEF7, 12, 18, camUI),
			0x22FFFFFF, 0x38FFFFFF, 0x34FFFFFF, 0x62FFFFFF, 0xFFE8EEF7, 12);
		tabCreateMainGroup.add(closeModalBtn);

		tabCreateMainGroup.add(OnlineUiKit.makeDivider(lx, my + 68, innerW, 0x24FFFFFF, camUI));

		// ROW 1: ROOM NAME (left 60%) + MAX PLAYERS 1-row [2 | 4 | 6 | 8] (right 40%)
		var r1Y:Float = my + 82;
		var nameW = Std.int(innerW * 0.58);
		var playersX:Float = lx + nameW + 18;
		var playersW:Int = innerW - nameW - 18;

		tabCreateMainGroup.add(MiuixUI.makeText(lx, r1Y, nameW, tr('online_room_name_lbl', 'ROOM NAME'), 10, OnlineUiKit.TXT_MUTED, true, LEFT, camUI));
		roomNameField = OnlineUiKit.themeInput(new MiuixInputField(lx, r1Y + 18, nameW, 44, OnlineManager.getNickname() + "'s Room", tr('online_room_name_ph', 'Enter room title'), 15, camUI));
		roomNameField.maxLength = 36;
		tabCreateMainGroup.add(roomNameField);

		tabCreateMainGroup.add(MiuixUI.makeText(playersX, r1Y, playersW, tr('online_max_players_lbl', 'MAX PLAYERS'), 10, OnlineUiKit.TXT_MUTED, true, LEFT, camUI));
		var counts:Array<Int> = [2, 4, 6, 8];
		var initPIdx:Int = counts.indexOf(_createMaxPlayers);
		if (initPIdx < 0) initPIdx = 1;
		createPlayersSeg = new MiuixSegmented(playersX, r1Y + 18, playersW, 44, ['2', '4', '6', '8'], initPIdx, function(idx:Int)
		{
			if (_tabSwitchLockFrames > 0) return;
			if (idx >= 0 && idx < counts.length) _createMaxPlayers = counts[idx];
		}, 14, camUI);
		createPlayersSeg.setTheme(0x36FFFFFF, 0xD4277AF7, 0x2EFFFFFF, 0xFFFFFFFF, 0xFFC6D2E6);
		tabCreateMainGroup.add(createPlayersSeg);

		// ROW 2: PRIVACY (Public | private) + CONNECTION (Online | local Wi-Fi)
		var r2Y:Float = my + 162;
		tabCreateMainGroup.add(makeHubText(lx, r2Y, colW, tr('online_privacy_lbl', 'PRIVACY'), 10, 0xFF9AA7BD, true, LEFT));
		createPrivacySeg = new MiuixSegmented(lx, r2Y + 18, colW, 44, [
			tr('online_public_btn', 'Public'),
			tr('online_private_btn', 'Private')
		], _createIsPrivate ? 1 : 0, function(idx:Int)
		{
			if (_tabSwitchLockFrames > 0) return;
			_createIsPrivate = (idx == 1);
			if (!_createIsPrivate)
				PsychUIInputText.focusOn = null;
			else if (roomPassField != null && roomPassField.text.trim().length == 0)
				roomPassField.text = Std.string(FlxG.random.int(1000, 9999));
			refreshCreateTabNetworkUI();
		}, 13, camUI);
		createPrivacySeg.setTheme(0x36FFFFFF, 0xD4F59E0B, 0x2EFFFFFF, 0xFFFFFFFF, 0xFFC6D2E6);
		tabCreateMainGroup.add(createPrivacySeg);

		tabCreateMainGroup.add(makeHubText(rx, r2Y, colW, tr('online_conn_mode', 'CONNECTION'), 10, 0xFF9AA7BD, true, LEFT));
		createConnSeg = new MiuixSegmented(rx, r2Y + 18, colW, 44, [
			'Online',
			tr('online_local_wifi_short', 'Local Wi-Fi')
		], _createIsLan ? 1 : 0, function(idx:Int)
		{
			if (_tabSwitchLockFrames > 0) return;
			_createIsLan = (idx == 1);
			refreshCreateTabNetworkUI();
		}, 13, camUI);
		createConnSeg.setTheme(0x36FFFFFF, 0xD4277AF7, 0x2EFFFFFF, 0xFFFFFFFF, 0xFFC6D2E6);
		tabCreateMainGroup.add(createConnSeg);

		// dynamic password strip
		var passY:Float = my + 236;
		createPublicHintTxt = MiuixUI.makeText(lx, passY + 12, innerW, tr('online_public_quiet_hint', 'Anyone can join open rooms. Switch to Private to add a password.'), 11, OnlineUiKit.TXT_MUTED, false, LEFT, camUI);
		tabCreateMainGroup.add(createPublicHintTxt);

		createPassLabel = MiuixUI.makeText(lx, passY + 13, 96, tr('online_pass_short_lbl', 'PASSWORD'), 10, OnlineUiKit.ACCENT_AMBER_TXT, true, LEFT, camUI);
		tabCreateMainGroup.add(createPassLabel);

		var pinBtnW = 82;
		roomPassField = OnlineUiKit.themeInput(new MiuixInputField(lx + 96, passY + 2, innerW - 96 - pinBtnW - 10, 40, '', tr('online_private_pass_ph', 'Type password or tap PIN...'), 14, camUI));
		roomPassField.maxLength = 24;
		tabCreateMainGroup.add(roomPassField);

		createPinBtn = OnlineUiKit.styleMiuixTertiary(new MiuixButton(lx + innerW - pinBtnW, passY + 2, pinBtnW, 40, tr('online_pin_btn', 'PIN'), function()
		{
			if (_tabSwitchLockFrames > 0) return;
			if (roomPassField != null)
				roomPassField.text = Std.string(FlxG.random.int(1000, 9999));
			FlxG.sound.play(Paths.sound('scrollMenu'), 0.45);
		}, OnlineUiKit.ACCENT_BLUE_BG, OnlineUiKit.ACCENT_BLUE_BG, OnlineUiKit.ACCENT_BLUE_TXT, 12, 13, camUI), 12);
		tabCreateMainGroup.add(createPinBtn);

		// row 3: custom skins + how to win
		var r3Y:Float = my + 294;
		tabCreateMainGroup.add(MiuixUI.makeText(lx, r3Y, colW, tr('online_custom_skins_lbl', 'CUSTOM SKINS'), 10, OnlineUiKit.TXT_MUTED, true, LEFT, camUI));
		createSkinsSeg = OnlineUiKit.themeSegmented(new MiuixSegmented(lx, r3Y + 18, colW, 44, [
			tr('online_skins_allowed', 'Allowed'),
			tr('online_skin_default', 'Song Default')
		], _createAllowSkins ? 0 : 1, function(idx:Int)
		{
			if (_tabSwitchLockFrames > 0) return;
			_createAllowSkins = (idx == 0);
			refreshCreateTabNetworkUI();
		}, 13, camUI), OnlineUiKit.ACCENT_GREEN);
		tabCreateMainGroup.add(createSkinsSeg);

		tabCreateMainGroup.add(MiuixUI.makeText(rx, r3Y, colW, tr('online_win_cond_lbl', 'HOW TO WIN'), 10, OnlineUiKit.TXT_MUTED, true, LEFT, camUI));
		createWinSeg = OnlineUiKit.themeSegmented(new MiuixSegmented(rx, r3Y + 18, colW, 44, [
			tr('online_win_score', 'Score'),
			tr('online_win_accuracy', 'Accuracy'),
			tr('online_win_misses_short', 'Misses')
		], _createWinCondIdx, function(idx:Int)
		{
			if (_tabSwitchLockFrames > 0) return;
			_createWinCondIdx = idx;
			refreshCreateRulesSummary();
		}, 12, camUI));
		tabCreateMainGroup.add(createWinSeg);

		// ROW 4: compact rules summary bar + [More rules ›]
		var r4Y:Float = my + 378;
		tabCreateMainGroup.add(makeHubGlassCard(lx, r4Y, innerW, 46, 14, 0x20FFFFFF, 0x2CFFFFFF, 1.0, 0.06));
		createRulesSummaryTxt = makeHubText(lx + 16, r4Y + 14, innerW - 170, '', 12, 0xFFAAB6CB, false, LEFT);
		tabCreateMainGroup.add(createRulesSummaryTxt);

		createAdvBtn = styleHubGlassBtn(new MiuixButton(lx + innerW - 144, r4Y + 7, 134, 32, tr('online_more_rules_btn', 'More Rules ›'), function()
		{
			if (_tabSwitchLockFrames > 0) return;
			FlxG.sound.play(Paths.sound('scrollMenu'), 0.5);
			setCreateAdvOpen(!_createAdvOpen);
		}, 0x22FFFFFF, 0x38FFFFFF, 0xFFE6EEFA, 10, 12, camUI),
			0x22FFFFFF, 0x38FFFFFF, 0x34FFFFFF, 0x62FFFFFF, 0xFFE6EEFA, 10);
		tabCreateMainGroup.add(createAdvBtn);

		// FOOTER: [Cancel] + [+ create room]
		var footY:Float = my + 450;
		var cancelBtn = styleHubGlassBtn(new MiuixButton(lx, footY, 160, 52, tr('online_cancel_btn', 'Cancel'), function()
		{
			if (_tabSwitchLockFrames > 0) return;
			FlxG.sound.play(Paths.sound('cancelMenu'), 0.55);
			switchTab(0);
		}, 0x22FFFFFF, 0x38FFFFFF, 0xFFE6EEFA, 14, 14, camUI),
			0x22FFFFFF, 0x38FFFFFF, 0x34FFFFFF, 0x62FFFFFF, 0xFFE6EEFA, 14);
		tabCreateMainGroup.add(cancelBtn);

		createRoomBtn = OnlineUiKit.styleMiuixSuccess(new MiuixButton(lx + 174, footY, innerW - 174, 52, '+  ' + tr('online_tab_create', 'Create Room'), function()
		{
			if (_tabSwitchLockFrames > 0) return;
			PsychUIInputText.focusOn = null;
			var wantLan:Bool = isCreateLanSelected();
			var wantedName:String = (roomNameField != null) ? roomNameField.text.trim() : '';
			if (wantedName.length == 0) wantedName = OnlineManager.getNickname() + "'s Room";
			var wantedLow = wantedName.toLowerCase();

			// prevent creating duplicate room names
			var nameTaken = false;
			if (!wantLan && OnlineManager.publicRooms != null)
			{
				for (rm in OnlineManager.publicRooms)
				{
					if (rm != null && rm.name != null && rm.name.trim().toLowerCase() == wantedLow)
					{
						nameTaken = true;
						break;
					}
				}
			}
			else if (wantLan && _lanRooms != null)
			{
				for (lr in _lanRooms)
				{
					if (lr != null && lr.roomName != null && lr.roomName.trim().toLowerCase() == wantedLow)
					{
						nameTaken = true;
						break;
					}
				}
			}
			if (nameTaken)
			{
				FlxG.sound.play(Paths.sound('cancelMenu'), 0.65);
				showNotice(tr('online_room_name_taken', 'A room with that name already exists! Choose another name.'), OnlineUiKit.ACCENT_RED_TXT);
				return;
			}

			setCreateAdvOpen(false);
			_cloudAutoConnectSilent = false;
			FlxG.sound.play(Paths.sound('confirmMenu'));
			var syncMode = (syncModeSeg != null && syncModeSeg.selectedIndex == 1) ? 'full' : 'song';
			var maxP = _createMaxPlayers;
			var winCond = switch (_createWinCondIdx)
			{
				case 1: 'accuracy';
				case 2: 'misses';
				default: 'score';
			};
			var shPol:String = switch (shadersModeSeg != null ? shadersModeSeg.selectedIndex : 1)
			{
				case 0: 'user';
				case 2: 'off';
				default: 'on';
			};
			var segIdx:Int = streamOptSeg != null ? streamOptSeg.selectedIndex : 1;
			var wantStreamOpt = (segIdx != 0);
			var wantStreamExt = (segIdx == 2);
			var wantFairLock:Bool = (fairLockSwitch != null) ? fairLockSwitch.checked : true;
			var passStr:String = (_createIsPrivate && roomPassField != null) ? roomPassField.text.trim() : '';
			if (_createIsPrivate && passStr.length == 0)
			{
				passStr = Std.string(FlxG.random.int(1000, 9999));
				if (roomPassField != null) roomPassField.text = passStr;
			}
			if (OnlineManager.needsCustomNickname()) { maybePromptRequiredNickname(null); return; }
			OnlineManager.createRoom(
				wantedName,
				_createIsPrivate,
				passStr,
				true,
				syncMode,
				wantStreamOpt,
				maxP,
				_createAllowSkins,
				winCond,
				false,
				shPol == 'off',
				wantLan,
				shPol,
				wantStreamExt,
				wantFairLock
			);
		}, OnlineUiKit.ACCENT_GREEN, OnlineUiKit.ACCENT_GREEN_HOVER, 0xFFFFFFFF, 14, 16, camUI), 14);
		tabCreateMainGroup.add(createRoomBtn);

		// floating more rules drawer
		createAdvGroup = new FlxGroup();
		tabCreateGroup.add(createAdvGroup);

		var advDim = OnlineUiKit.makeModalBackdrop(OnlineUiKit.WINDOW_DIM, 1.0, camUI);
		createAdvGroup.add(advDim);

		var aw = Std.int(Math.min(820, FlxG.width - 64));
		var ah = 390;
		var ax:Float = Math.floor((FlxG.width - aw) * 0.5);
		var ay:Float = Math.floor((FlxG.height - ah) * 0.5);
		var advPadX = 26;
		var advColGap = 18;
		var aColW = Std.int((aw - advPadX * 2 - advColGap) * 0.5);
		var advLx:Float = ax + advPadX;
		var advRx:Float = advLx + aColW + advColGap;

		createAdvGroup.add(makeHubGlassCard(ax, ay, aw, ah, 24, 0xD8121622, 0x52FFFFFF, 1.2, 0.10));
		createAdvGroup.add(makeHubText(advLx, ay + 20, aw - 200, tr('online_more_rules_title', 'More Rules'), 20, 0xFFF6F9FF, true, LEFT));
		createAdvGroup.add(styleHubGlassBtn(new MiuixButton(ax + aw - advPadX - 130, ay + 16, 130, 36, tr('online_done_btn', 'Done'), function()
		{
			FlxG.sound.play(Paths.sound('confirmMenu'), 0.45);
			setCreateAdvOpen(false);
		}, 0xD4277AF7, 0xEB3E8BFF, 0xFFFFFFFF, 12, 13, camUI),
			0xD4277AF7, 0xEB3E8BFF, 0x8093C5FD, 0xA8BFDBFE, 0xFFFFFFFF, 12));
		createAdvGroup.add(OnlineUiKit.makeDivider(advLx, ay + 66, aw - advPadX * 2, 0x24FFFFFF, camUI));

		// TOP LEFT: visual shaders
		var topY:Float = ay + 82;
		createAdvGroup.add(makeHubGlassCard(advLx, topY, aColW, 134, 16, 0x20FFFFFF, 0x2EFFFFFF, 1.0, 0.06));
		createAdvGroup.add(makeHubText(advLx + 16, topY + 14, aColW - 32, tr('online_shaders_policy_lbl', 'Visual Shaders'), 13, 0xFFF4F7FC, true, LEFT));
		shadersModeSeg = new MiuixSegmented(advLx + 16, topY + 42, aColW - 32, 36, [
			tr('online_shaders_user', 'Player Choice'),
			tr('online_shaders_on', 'Force ON'),
			tr('online_shaders_off', 'Force OFF')
		], 1, function(_) { refreshShadersPolicyDesc(); refreshCreateRulesSummary(); }, 11, camUI);
		shadersModeSeg.setTheme(0x36FFFFFF, 0xD4277AF7, 0x2EFFFFFF, 0xFFFFFFFF, 0xFFC6D2E6);
		createAdvGroup.add(shadersModeSeg);
		shadersDescTxt = makeHubText(advLx + 16, topY + 88, aColW - 32, tr('online_shaders_on_desc', "Everyone sees the mod's shaders and effects."), 11, 0xFF7CB8FF, false, LEFT);
		createAdvGroup.add(shadersDescTxt);

		// TOP RIGHT: song sharing mode
		createAdvGroup.add(makeHubGlassCard(advRx, topY, aColW, 134, 16, 0x20FFFFFF, 0x2EFFFFFF, 1.0, 0.06));
		createAdvGroup.add(makeHubText(advRx + 16, topY + 14, aColW - 32, tr('online_sync_policy_lbl', 'Song Sharing Mode'), 13, 0xFFF4F7FC, true, LEFT));
		syncModeSeg = new MiuixSegmented(advRx + 16, topY + 42, aColW - 32, 36, [
			tr('online_sync_fast', 'Quick Stream'),
			tr('online_sync_full_short', 'Full Mod Pack')
		], 0, function(idx)
		{
			if (idx == 1)
			{
				syncModeSeg.selectedIndex = 0;
				refreshSyncModeDesc();
				PsychUIInputText.focusOn = null;
				openSubState(new OnlineFullModConfirmSubState(function(accepted:Bool)
				{
					if (!exists || !alive) return;
					if (accepted)
					{
						syncModeSeg.selectedIndex = 1;
					}
					refreshSyncModeDesc();
					refreshStreamOptDesc();
					refreshCreateRulesSummary();
				}));
				return;
			}
			refreshSyncModeDesc();
			refreshCreateRulesSummary();
		}, 11, camUI);
		syncModeSeg.setTheme(0x36FFFFFF, 0xD4277AF7, 0x2EFFFFFF, 0xFFFFFFFF, 0xFFC6D2E6);
		createAdvGroup.add(syncModeSeg);
		syncModeDescTxt = makeHubText(advRx + 16, topY + 88, aColW - 32, '', 11, 0xFF9AA7BD, false, LEFT);
		createAdvGroup.add(syncModeDescTxt);

		// BOTTOM LEFT: transfer quality
		var botRowY:Float = topY + 148;
		createAdvGroup.add(makeHubGlassCard(advLx, botRowY, aColW, 134, 16, 0x20FFFFFF, 0x2EFFFFFF, 1.0, 0.06));
		createAdvGroup.add(makeHubText(advLx + 16, botRowY + 14, aColW - 32, tr('online_transfer_quality_lbl', 'Transfer Quality'), 13, 0xFFF4F7FC, true, LEFT));
		streamOptSeg = new MiuixSegmented(advLx + 16, botRowY + 42, aColW - 32, 36, [
			tr('online_opt_slow', 'Original'),
			tr('online_opt_fast', 'Balanced'),
			tr('online_opt_extreme', 'Ultra Light')
		], 1, function(idx)
		{
			refreshStreamOptDesc();
			refreshCreateRulesSummary();
		}, 11, camUI);
		streamOptSeg.setTheme(0x36FFFFFF, 0xD4277AF7, 0x2EFFFFFF, 0xFFFFFFFF, 0xFFC6D2E6);
		createAdvGroup.add(streamOptSeg);
		streamOptDescTxt = makeHubText(advLx + 16, botRowY + 88, aColW - 32, '', 11, 0xFF7CB8FF, false, LEFT);
		createAdvGroup.add(streamOptDescTxt);

		// BOTTOM RIGHT: fair play toggle
		createAdvGroup.add(makeHubGlassCard(advRx, botRowY, aColW, 134, 16, 0x20FFFFFF, 0x2EFFFFFF, 1.0, 0.06));
		fairLockSwitch = OnlineUiKit.themeSwitch(new MiuixSwitch(advRx + 16, botRowY + 24, aColW - 32, tr('online_fair_lock_sw', 'Fair play'), true, function(_) refreshCreateRulesSummary(), 14, camUI));
		createAdvGroup.add(fairLockSwitch);
		createAdvGroup.add(makeHubText(advRx + 16, botRowY + 68, aColW - 32, tr('online_fair_lock_desc', 'Keeps notes visible & disables pause.'), 11, 0xFF9AA7BD, false, LEFT));

		refreshShadersPolicyDesc();
		refreshSyncModeDesc();
		refreshStreamOptDesc();
		setCreateAdvOpen(false);
		refreshCreateTabNetworkUI();
	}

	function refreshShadersPolicyDesc()
	{
		if (shadersDescTxt == null || shadersModeSeg == null) return;
		switch (shadersModeSeg.selectedIndex)
		{
			case 0:
				shadersDescTxt.text = tr('online_shaders_user_desc', 'Uses each player own Shaders setting.');
				shadersDescTxt.color = OnlineUiKit.TXT_MUTED;
			case 2:
				shadersDescTxt.text = tr('online_shaders_off_desc', 'Disables shaders for everyone to boost FPS.');
				shadersDescTxt.color = OnlineUiKit.ACCENT_AMBER_TXT;
			default:
				shadersDescTxt.text = tr('online_shaders_on_desc', "Everyone sees the mod's shaders and effects.");
				shadersDescTxt.color = OnlineUiKit.ACCENT_BLUE_TXT;
		}
	}

	function setCreateAdvOpen(open:Bool)
	{
		_createAdvOpen = open;
		if (createAdvGroup != null)
		{
			createAdvGroup.visible = open;
			createAdvGroup.active = open;
		}
		if (tabCreateMainGroup != null)
			tabCreateMainGroup.active = (curTab == 1 && !open);
		if (!open)
			refreshCreateRulesSummary();
	}

	function refreshCreateRulesSummary()
	{
		if (createRulesSummaryTxt == null) return;
		var shTxt:String = switch (shadersModeSeg != null ? shadersModeSeg.selectedIndex : 1)
		{
			case 0: tr('online_shaders_user', 'Player Choice');
			case 2: tr('online_shaders_off', 'Force OFF');
			default: tr('online_shaders_on', 'Force ON');
		};
		var syncTxt:String = (syncModeSeg != null && syncModeSeg.selectedIndex == 1)
			? tr('online_sync_full_short', 'Full Mod Pack')
			: tr('online_sync_fast', 'Quick Stream');
		var fairTxt:String = (fairLockSwitch != null && !fairLockSwitch.checked) ? 'OFF' : 'ON';
		createRulesSummaryTxt.text = 'Fair play: $fairTxt  |  Shaders: $shTxt  |  $syncTxt';
	}

	inline function isCreateLanSelected():Bool
	{
		return _createIsLan;
	}

	function refreshStreamOptDesc()
	{
		if (streamOptDescTxt == null || streamOptSeg == null) return;
		var isOff = (streamOptSeg.selectedIndex == 0);
		var isExt = (streamOptSeg.selectedIndex == 2);
		if (isOff)
		{
			streamOptDescTxt.text = tr('online_opt_off_desc', 'Original: Sends untouched files (slower transfers).');
			streamOptDescTxt.color = OnlineUiKit.TXT_MUTED;
		}
		else if (isExt)
		{
			streamOptDescTxt.text = tr('online_opt_ext_desc', 'Ultra Light: Smallest files and fastest load for phones.');
			streamOptDescTxt.color = OnlineUiKit.ACCENT_AMBER_TXT;
		}
		else
		{
			streamOptDescTxt.text = tr('online_opt_lite_desc', 'Balanced: Fast transfers keeping crisp visual quality.');
			streamOptDescTxt.color = OnlineUiKit.ACCENT_BLUE_TXT;
		}
	}

	function refreshCreateTabNetworkUI()
	{
		var lan:Bool = isCreateLanSelected();
		var priv:Bool = _createIsPrivate;

		if (createPrivacySeg != null)
		{
			createPrivacySeg.selectedIndex = priv ? 1 : 0;
			OnlineUiKit.themeSegmented(createPrivacySeg, priv ? OnlineUiKit.ACCENT_AMBER : OnlineUiKit.ACCENT_BLUE);
		}
		if (createConnSeg != null)
		{
			createConnSeg.selectedIndex = lan ? 1 : 0;
			OnlineUiKit.themeSegmented(createConnSeg, lan ? OnlineUiKit.ACCENT_GREEN : OnlineUiKit.ACCENT_BLUE);
		}
		if (createSkinsSeg != null)
		{
			createSkinsSeg.selectedIndex = _createAllowSkins ? 0 : 1;
			OnlineUiKit.themeSegmented(createSkinsSeg, _createAllowSkins ? OnlineUiKit.ACCENT_GREEN : OnlineUiKit.ACCENT_BLUE);
		}

		if (createPublicHintTxt != null) createPublicHintTxt.visible = !priv;
		if (createPassLabel != null) createPassLabel.visible = priv;
		if (roomPassField != null)
		{
			roomPassField.visible = priv;
			roomPassField.active = priv && !_createAdvOpen;
		}
		if (createPinBtn != null)
		{
			createPinBtn.visible = priv;
			createPinBtn.active = priv && !_createAdvOpen;
		}

		refreshSyncModeDesc();
		refreshStreamOptDesc();
		refreshCreateRulesSummary();
	}

	function buildSettingsTab()
	{
		if (_settingsTabBuilt) return;
		_settingsTabBuilt = true;
		if (tabSettingsGroup == null)
		{
			tabSettingsGroup = new FlxGroup();
			add(tabSettingsGroup);
		}

		var y0:Float = _oy + 68;
		var colGap = 18;
		var leftW = Std.int((_panelW - colGap) * 0.54);
		var rightW:Int = _panelW - leftW - colGap;
		var cardH:Int = FlxG.height - Std.int(y0) - 22;
		var lInnerW:Int = leftW - 44;
		var rInnerW:Int = rightW - 44;

		// LEFT CARD: frosted-glass player card
		tabSettingsGroup.add(makeHubGlassCard(_ox, y0, leftW, cardH, 24, 0xA8121622, 0x42FFFFFF, 1.1, 0.10));
		tabSettingsGroup.add(makeHubText(_ox + 22, y0 + 18, lInnerW, tr('online_profile_title', 'Your Player Card'), 20, 0xFFF6F9FF, true, LEFT));
		tabSettingsGroup.add(makeHubText(_ox + 22, y0 + 44, lInnerW, tr('online_profile_sub', 'Name and skin shown in rooms'), 11, 0xFF9AA7BD, false, LEFT));

		tabSettingsGroup.add(makeHubText(_ox + 22, y0 + 76, 220, tr('online_nickname_lbl', 'Display Name'), 11, 0xFF9AA7BD, true, LEFT));
		nickField = OnlineUiKit.themeInput(new MiuixInputField(_ox + 22, y0 + 94, lInnerW, 42, OnlineManager.getNickname(), tr('online_nickname_ph', 'Your player name'), 15, camUI));
		nickField.maxLength = 24;
		nickField.onChange = function(prev, cur)
		{
			var cleanCur:String = OnlineManager.stripNamePrefix(cur);
			if (cleanCur.length >= 2 && !OnlineManager.isDefaultGuestNickname(cleanCur))
			{
				OnlineManager.setNickname(cleanCur);
				if (roomNameField != null && (roomNameField.text == prev.trim() + "'s Room" || roomNameField.text.trim().length == 0))
					roomNameField.text = cleanCur + "'s Room";
			}
		};
		tabSettingsGroup.add(nickField);

		// equipped Character showcase card
		var skinCardY:Float = y0 + 150;
		var skinCardH = 222;
		tabSettingsGroup.add(makeHubGlassCard(_ox + 22, skinCardY, lInnerW, skinCardH, 16, 0x20FFFFFF, 0x2CFFFFFF, 1.0, 0.08));

		// framed avatar well
		var avX:Float = _ox + 38;
		var avY:Float = skinCardY + 18;
		var avSize = 84;
		tabSettingsGroup.add(OnlineUiKit.makeGlassPanel(avX, avY, avSize, avSize, OnlineUiKit.BG_CARD, 16, 0, 0.0, false, camUI));
		_profileIconCenterX = avX + avSize * 0.5;
		_profileIconCenterY = avY + avSize * 0.5;
		profileIconGroup = new FlxGroup();
		tabSettingsGroup.add(profileIconGroup);

		var txX:Float = avX + avSize + 18;
		var txW:Int = lInnerW - avSize - 52;
		tabSettingsGroup.add(MiuixUI.makeText(txX, avY + 4, txW, tr('online_equipped_skin_lbl', 'Equipped Character'), 11, OnlineUiKit.TXT_MUTED, true, LEFT, camUI));

		skinTitleTxt = MiuixUI.makeText(txX, avY + 26, txW, tr('online_skin_default', 'Song Default'), 20, OnlineUiKit.TXT_PRIMARY, true, LEFT, camUI);
		tabSettingsGroup.add(skinTitleTxt);
		skinSummaryTxt = MiuixUI.makeText(txX, avY + 54, txW, '', 11, OnlineUiKit.TXT_MUTED, false, LEFT, camUI);
		tabSettingsGroup.add(skinSummaryTxt);

		customSkinsSwitch = OnlineUiKit.themeSwitch(new MiuixSwitch(_ox + 38, skinCardY + 120, lInnerW - 32,
			tr('online_show_custom_skins_toggle', "Show Other Players' Custom Skins"), ClientPrefs.data.onlineCustomSkins, function(val:Bool)
			{
				ClientPrefs.data.onlineCustomSkins = val;
				ClientPrefs.saveSettings();
			}, 13, camUI));
		tabSettingsGroup.add(customSkinsSwitch);
		tabSettingsGroup.add(MiuixUI.makeText(_ox + 38, skinCardY + 150, lInnerW - 96, tr('online_show_skins_sub', "Turn off to keep every song's original characters"), 10, OnlineUiKit.TXT_MUTED, false, LEFT, camUI));

		var chooseSkinBtn = OnlineUiKit.styleMiuixPrimary(new MiuixButton(_ox + 38, skinCardY + skinCardH - 52, lInnerW - 32, 40, tr('online_open_char_studio', 'Customize Character'), openSkinPicker,
			OnlineUiKit.ACCENT_BLUE, OnlineUiKit.ACCENT_BLUE_HOVER, 0xFFFFFFFF, 14, 14, camUI), 14);
		tabSettingsGroup.add(chooseSkinBtn);

		var accY:Float = skinCardY + skinCardH + 14;
		var accH = Std.int(Math.max(76, cardH - (accY - y0) - 18));
		tabSettingsGroup.add(makeHubGlassCard(_ox + 22, accY, lInnerW, accH, 16, 0x20FFFFFF, 0x30FFFFFF, 1.0, 0.08, false));
		settingsAccTitleTxt = makeHubText(_ox + 38, accY + 16, lInnerW - 184, tr('online_account_title', 'Uli Account'), 15, 0xFFF6F9FF, true, LEFT);
		tabSettingsGroup.add(settingsAccTitleTxt);
		settingsAccSubTxt = makeHubText(_ox + 38, accY + 40, lInnerW - 184, tr('online_account_strip_sub', 'Sign in for stats and friends'), 11, 0xFF9AA7BD, false, LEFT);
		tabSettingsGroup.add(settingsAccSubTxt);
		var settingsAccBtn = styleHubGlassBtn(new MiuixButton(_ox + 22 + lInnerW - 154, accY + Math.floor((accH - 38) * 0.5), 140, 38, tr('online_manage_account_btn', 'Manage Account'), openAccountModal,
			0x28FFFFFF, 0x42FFFFFF, 0xFFF4F7FC, 12, 12, camUI), 0x28FFFFFF, 0x42FFFFFF, 0x46FFFFFF, 0x72FFFFFF, 0xFFF4F7FC, 12);
		tabSettingsGroup.add(settingsAccBtn);

		var rx:Float = _ox + leftW + colGap;
		var topCardH = 308;
		tabSettingsGroup.add(makeHubGlassCard(rx, y0, rightW, topCardH, 24, 0xA8121622, 0x42FFFFFF, 1.1, 0.10));
		tabSettingsGroup.add(makeHubText(rx + 22, y0 + 16, rInnerW, tr('online_net_wifi_title', 'Connection'), 20, 0xFFF6F9FF, true, LEFT));
		tabSettingsGroup.add(makeHubText(rx + 22, y0 + 42, rInnerW, tr('online_net_wifi_sub', 'Online server and local Wi-Fi'), 11, 0xFF9AA7BD, false, LEFT));

		tabSettingsGroup.add(makeHubGlassCard(rx + 22, y0 + 68, rInnerW, 66, 14, 0x20FFFFFF, 0x2CFFFFFF, 1.0, 0.07));
		cloudInfoTxt = MiuixUI.makeText(rx + 36, y0 + 78, rInnerW - 28, '', 13, OnlineUiKit.TXT_PRIMARY, false, LEFT, camUI);
		tabSettingsGroup.add(cloudInfoTxt);

		// custom / regional server switcher (accounts are isolated per server)
		var srvY:Float = y0 + 144;
		var srvDefaultW = 76;
		var srvApplyW = 64;
		var srvFieldW:Int = rInnerW - srvApplyW - srvDefaultW - 14;
		var applyServerAction = function()
		{
			if (serverUrlField == null) return;
			PsychUIInputText.focusOn = null;
			var entered = OnlineManager.normalizeServerUrl(serverUrlField.text);
			serverUrlField.text = entered;
			_cloudAutoConnectSilent = false;
			OnlineManager.setCustomServerUrl(entered, function()
			{
				if (!exists || !alive || OnlineManager.isLanMode) return;
				OnlineManager.requestRoomList();
			});
			refreshAccountAndFriendsButtons();
			refreshConnectionStatus();
			var msg = entered.length > 0
				? tr('online_server_switched', 'Switched server. Accounts are stored separately per server.')
				: tr('online_server_official', 'Using official server.');
			showNotice(msg, OnlineUiKit.ACCENT_BLUE_TXT);
		};
		serverUrlField = OnlineUiKit.themeInput(new MiuixInputField(rx + 22, srvY, srvFieldW, 38, OnlineManager.getCustomServerUrl(),
			tr('online_server_ph', 'Official server (or wss://...)'), 11, camUI));
		serverUrlField.onSubmit = applyServerAction;
		tabSettingsGroup.add(serverUrlField);

		serverApplyBtn = OnlineUiKit.styleMiuixPrimary(new MiuixButton(rx + 22 + srvFieldW + 7, srvY, srvApplyW, 38, tr('online_server_apply', 'Use'), applyServerAction,
			OnlineUiKit.ACCENT_BLUE, OnlineUiKit.ACCENT_BLUE_HOVER, 0xFFFFFFFF, 11, 12, camUI), 11);
		tabSettingsGroup.add(serverApplyBtn);

		serverDefaultBtn = OnlineUiKit.styleMiuixSecondary(new MiuixButton(rx + 22 + srvFieldW + srvApplyW + 14, srvY, srvDefaultW, 38, tr('online_server_default', 'Official'), function()
		{
			if (serverUrlField != null) serverUrlField.text = '';
			applyServerAction();
		}, OnlineUiKit.BTN_SECONDARY, OnlineUiKit.BTN_SECONDARY_HOVER, OnlineUiKit.BTN_SECONDARY_TXT, 11, 11, camUI), 11);
		tabSettingsGroup.add(serverDefaultBtn);

		var btnY:Float = y0 + 194;
		var twoBtnW = Std.int((rInnerW - 10) * 0.5);
		connectBtn = OnlineUiKit.styleMiuixSecondary(new MiuixButton(rx + 22, btnY, twoBtnW, 40, tr('online_reconnect_btn', 'Reconnect'), function()
		{
			PsychUIInputText.focusOn = null;
			_cloudAutoConnectSilent = false;
			if (!OnlineManager.connected || OnlineManager.isLanMode)
			{
				OnlineManager.connectAuto(function()
				{
					if (!exists || !alive || OnlineManager.isLanMode) return;
					OnlineManager.requestRoomList();
				});
			}
			else
			{
				OnlineManager.requestRoomList();
			}
			refreshConnectionStatus();
		}, OnlineUiKit.BTN_SECONDARY, OnlineUiKit.BTN_SECONDARY_HOVER, OnlineUiKit.BTN_SECONDARY_TXT, 12, 13, camUI), 12);
		tabSettingsGroup.add(connectBtn);

		switchLanBtn = OnlineUiKit.styleMiuixTertiary(new MiuixButton(rx + 22 + twoBtnW + 10, btnY, rInnerW - twoBtnW - 10, 40, tr('online_switch_lan_btn', 'Change to Wifi LAN mode'), function()
		{
			OnlineManager.setLanMode(!OnlineManager.isLanMode);
			_cachedLanIp = LanDiscovery.getPrimaryLocalIp(true);
			refreshConnectionStatus();
		}, OnlineUiKit.ACCENT_BLUE_BG, OnlineUiKit.ACCENT_BLUE_BG, OnlineUiKit.ACCENT_BLUE_TXT, 12, 12, camUI), 12);
		tabSettingsGroup.add(switchLanBtn);

		// lAN-only utility buttons
		var lanY:Float = y0 + 246;
		#if windows
		var nBtnGap = 8;
		var nBtnW = Std.int((rInnerW - nBtnGap * 2) / 3);
		#else
		var nBtnGap = 10;
		var nBtnW = Std.int((rInnerW - nBtnGap) / 2);
		#end
		copyLanIpBtn = OnlineUiKit.styleMiuixTertiary(new MiuixButton(rx + 22, lanY, nBtnW, 34, tr('online_copy_ip_short', 'Copy IP'), copyLocalIpAction,
			OnlineUiKit.ACCENT_BLUE_BG, OnlineUiKit.ACCENT_BLUE_BG, OnlineUiKit.ACCENT_BLUE_TXT, 10, 11, camUI), 10);
		tabSettingsGroup.add(copyLanIpBtn);

		lanRefreshIpBtn = OnlineUiKit.styleMiuixSecondary(new MiuixButton(rx + 22 + nBtnW + nBtnGap, lanY, nBtnW, 34, tr('online_refresh_ip_btn', 'Refresh IP'), function()
		{
			_cachedLanIp = LanDiscovery.getPrimaryLocalIp(true);
			refreshConnectionStatus();
			showNotice(tr('online_ip_updated', 'Local IP updated: {1}', [_cachedLanIp]), OnlineUiKit.ACCENT_BLUE_TXT);
		}, OnlineUiKit.BTN_SECONDARY, OnlineUiKit.BTN_SECONDARY_HOVER, OnlineUiKit.BTN_SECONDARY_TXT, 10, 11, camUI), 10);
		tabSettingsGroup.add(lanRefreshIpBtn);

		#if windows
		firewallAllowBtn = OnlineUiKit.styleMiuixSecondary(new MiuixButton(rx + 22 + (nBtnW + nBtnGap) * 2, lanY, rInnerW - (nBtnW + nBtnGap) * 2, 34, tr('online_allow_firewall', 'Allow Firewall'), triggerFirewallAllow,
			OnlineUiKit.ACCENT_AMBER_BG, OnlineUiKit.ACCENT_AMBER, OnlineUiKit.ACCENT_AMBER_TXT, 10, 11, camUI), 10);
		tabSettingsGroup.add(firewallAllowBtn);
		#end

		lanHintTxt = MiuixUI.makeText(rx + 22, y0 + 252, rInnerW, tr('online_server_account_hint', 'Changing servers switches to that server\'s own account session.'), 10, OnlineUiKit.TXT_MUTED, false, LEFT, camUI);
		tabSettingsGroup.add(lanHintTxt);

		var cacheY:Float = y0 + topCardH + 14;
		var cacheH:Int = cardH - topCardH - 14;
		tabSettingsGroup.add(makeHubGlassCard(rx, cacheY, rightW, cacheH, 24, 0xA8121622, 0x42FFFFFF, 1.1, 0.10));
		tabSettingsGroup.add(makeHubText(rx + 22, cacheY + 14, rInnerW, tr('online_cache_title', 'Downloaded Online Songs'), 19, 0xFFF6F9FF, true, LEFT));
		tabSettingsGroup.add(makeHubText(rx + 22, cacheY + 38, rInnerW, tr('online_cache_sub', 'Temporary room song cache'), 11, 0xFF9AA7BD, false, LEFT));

		var boxH = Std.int(Math.max(82, cacheH - 118));
		tabSettingsGroup.add(makeHubGlassCard(rx + 22, cacheY + 62, rInnerW, boxH, 14, 0x20FFFFFF, 0x2CFFFFFF, 1.0, 0.07));
		cacheUsageBigTxt = MiuixUI.makeText(rx + 36, cacheY + 70, rInnerW - 28, '0 B', 22, 0xFF7DD3FC, true, LEFT, camUI);
		tabSettingsGroup.add(cacheUsageBigTxt);

		_cacheBarMaxW = rInnerW - 28;
		tabSettingsGroup.add(MiuixUI.makeRoundedSprite(rx + 36, cacheY + 100, _cacheBarMaxW, 8, OnlineUiKit.BORDER_SUBTLE, 4, 0, 0, camUI));
		cacheBarFill = MiuixUI.makeRoundedSprite(rx + 36, cacheY + 100, 16, 8, OnlineUiKit.ACCENT_BLUE, 4, 0, 0, camUI);
		tabSettingsGroup.add(cacheBarFill);

		cacheDetailTxt = MiuixUI.makeText(rx + 36, cacheY + 114, rInnerW - 28, '', 11, OnlineUiKit.TXT_MUTED, false, LEFT, camUI);
		tabSettingsGroup.add(cacheDetailTxt);

		tabSettingsGroup.add(MiuixUI.makeText(rx + 22, cacheY + cacheH - 38, rInnerW - 156, tr('online_cache_safe_note', 'Your Mods folder is never modified'), 11, OnlineUiKit.ACCENT_GREEN_TXT, false, LEFT, camUI));

		var clearCacheBtn = OnlineUiKit.styleMiuixDangerSoft(new MiuixButton(rx + rightW - 22 - 144, cacheY + cacheH - 46, 144, 34, tr('online_clear_cache_btn', 'Free Up Space'), function()
		{
			#if sys
			OnlineModSync.clearOnlineCache();
			#end
			refreshCacheLabel();
			showNotice(tr('online_cache_cleared_notice', 'Temporary online song downloads cleared. Your permanent Mods folder was untouched.'), OnlineUiKit.ACCENT_GREEN_TXT);
		}, OnlineUiKit.ACCENT_RED_BG, OnlineUiKit.ACCENT_RED, OnlineUiKit.ACCENT_RED_TXT, 11, 12, camUI), 11);
		tabSettingsGroup.add(clearCacheBtn);

		refreshSkinLabels();
		refreshCacheLabel();
	}

	function rebuildProfileSkinAvatar()
	{
		if (profileIconGroup == null) return;
		var sk = OnlineManager.getSkin();
		if (sk == null) sk = '';
		sk = sk.trim();
		if (sk == _lastSettingsIconSkin && profileIconGroup.length > 0)
			return;
		_lastSettingsIconSkin = sk;

		clearGroupDestroy(profileIconGroup);
		var iconKey = 'bf';
		var diskIconPath:String = null;
		#if sys
		if (sk.length > 0)
		{
			var src = OnlineCharPreviewUtil.findSkinSourceAnywhere(sk, '');
			if (src != null)
			{
				if (src.kind == 'vanilla')
				{
					iconKey = src.actualId;
					try
					{
						var rawChar = Paths.getTextFromFile('characters/${src.actualId}.json', true);
						if (rawChar != null && rawChar.length > 0)
						{
							var co:Dynamic = haxe.Json.parse(rawChar);
							if (co != null && co.healthicon != null && Std.string(co.healthicon).trim().length > 0)
								iconKey = Std.string(co.healthicon).trim();
						}
					}
					catch (_:Dynamic) {}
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

		try
		{
			if (diskIconPath == null || diskIconPath.length == 0)
			{
				var centered = OnlineUiKit.makeCenteredCharIcon(iconKey, 68, camUI);
				centered.x = Math.round(_profileIconCenterX - centered.width * 0.5);
				centered.y = Math.round(_profileIconCenterY - centered.height * 0.5);
				profileIconGroup.add(centered);
				return;
			}
			var ic = new HealthIcon(iconKey, true);
			ic.changeIcon(iconKey, true, 'disk::' + diskIconPath);
			var maxDim = Math.max(1.0, Math.max(ic.frameWidth, ic.frameHeight));
			var sc = Math.min(0.52, 68.0 / maxDim);
			ic.autoAdjustOffset = false;
			ic.scale.set(sc, sc);
			ic.updateHitbox();
			ic.origin.set(ic.frameWidth * 0.5, ic.frameHeight * 0.5);
			ic.offset.set(0.5 * (ic.frameWidth - ic.width), 0.5 * (ic.frameHeight - ic.height));
			ic.scrollFactor.set();
			ic.cameras = [camUI];
			ic.x = Math.round(_profileIconCenterX - ic.width * 0.5);
			ic.y = Math.round(_profileIconCenterY - ic.height * 0.5);
			profileIconGroup.add(ic);
		}
		catch (_:Dynamic) {}
	}

	function ensureTabBuilt(idx:Int)
	{
		if (idx == 1 && !_createTabBuilt)
		{
			buildCreateTab();
		}
		else if (idx == 2 && !_settingsTabBuilt)
		{
			buildSettingsTab();
		}
	}

	function switchTab(idx:Int)
	{
		if (idx < 0) idx = 0;
		ensureTabBuilt(idx);
		var changed = (curTab != idx);
		curTab = idx;
		PsychUIInputText.focusOn = null;
		if (idx != 1 && _createAdvOpen)
			setCreateAdvOpen(false);

		// unified hub stays visible behind create room modal
		if (tabHubGroup != null)
		{
			tabHubGroup.visible = (idx == 0 || idx == 1);
			tabHubGroup.active = (idx == 0);
		}
		if (headerGroup != null)
		{
			headerGroup.visible = true;
			headerGroup.active = (idx != 1);
		}
		if (headerSubTxt != null)
		{
			headerSubTxt.visible = (idx == 2);
			if (idx == 2) headerSubTxt.text = '/  ' + tr('online_hub_settings', 'Settings');
		}
		if (headerSettingsBtn != null)
		{
			if (idx == 2)
				styleHubGlassBtn(headerSettingsBtn, 0xCC277AF7, 0xE63E8BFF, 0x8093C5FD, 0xAA93C5FD, 0xFFFFFFFF, 14);
			else
				styleHubGlassBtn(headerSettingsBtn, 0xAE141926, 0xCC222B3F, 0x46FFFFFF, 0x72FFFFFF, 0xFFF2F6FF, 14);
		}
		if (tabCreateGroup != null)
		{
			tabCreateGroup.visible = (idx == 1);
			tabCreateGroup.active = (idx == 1);
		}
		if (tabCreateMainGroup != null)
			tabCreateMainGroup.active = (idx == 1 && !_createAdvOpen);
		if (tabSettingsGroup != null)
		{
			tabSettingsGroup.visible = (idx == 2);
			tabSettingsGroup.active = (idx == 2);
		}
		if (changed) _tabSwitchLockFrames = 2;

		if (idx == 0)
		{
			refreshAccountAndFriendsButtons();
			refreshSkinLabels();
			refreshConnectionStatus();
			#if sys
			LanDiscovery.sendProbeNow();
			#end
			if (OnlineManager.connected && !OnlineManager.isLanMode)
				OnlineManager.requestRoomList();
			rebuildUnifiedRoomList();
		}
		else if (idx == 1)
		{
			if (roomNameField != null && roomNameField.text.trim().length == 0)
				roomNameField.text = OnlineManager.getNickname() + "'s Room";
			refreshCreateTabNetworkUI();
		}
		else if (idx == 2)
		{
			rebuildProfileSkinAvatar();
			#if sys
			sys.thread.Thread.create(function()
			{
				var freshIp = LanDiscovery.getPrimaryLocalIp(true);
				OnlineManager.runOnMain(function()
				{
					if (!exists || !alive) return;
					if (freshIp != null && freshIp.length > 0 && freshIp != _cachedLanIp)
					{
						_cachedLanIp = freshIp;
						refreshConnectionStatus();
					}
				});
			});
			#end
			refreshCacheLabel();
			refreshSkinLabels();
			refreshConnectionStatus();
		}
	}

	function getSkinBtnLabel():String
	{
		var sk = OnlineManager.getSkin();
		if (sk.length == 0) return tr('online_skin_btn_default', 'Skin: Default');
		var shortSk = sk.length > 14 ? (sk.substr(0, 13) + '.') : sk;
		return tr('online_skin_btn_fmt', 'Skin: {1}', [shortSk]);
	}

	function refreshSkinLabels()
	{
		var sk = OnlineManager.getSkin();
		var disp = formatSkinDisplay(sk);
		if (hubSkinTxt != null)
			hubSkinTxt.text = disp;
		if (skinTitleTxt != null)
			skinTitleTxt.text = sk.length > 0 ? sk : tr('online_skin_default', 'Song Default');
		if (skinKindPillTxt != null)
		{
			skinKindPillTxt.text = sk.length > 0 ? 'CUSTOM SKIN' : 'AUTO';
			skinKindPillTxt.color = sk.length > 0 ? OnlineUiKit.ACCENT_VIOLET_TXT : OnlineUiKit.ACCENT_BLUE_TXT;
		}
		if (skinSummaryTxt != null)
			skinSummaryTxt.text = sk.length > 0
				? tr('online_skin_equipped_desc', 'Shown in rooms that allow custom skins.')
				: tr('online_skin_default_desc', 'Uses each song default character.');
		if (settingsAccTitleTxt != null && settingsAccSubTxt != null)
		{
			if (OnlineManager.isLoggedIn() && OnlineManager.account != null)
			{
				settingsAccTitleTxt.text = '@' + OnlineManager.account.username + ' (' + tr('online_signed_in_short', 'Signed in') + ')';
				settingsAccSubTxt.text = '${OnlineManager.account.wins} wins | ${OnlineManager.account.matches} matches';
				settingsAccSubTxt.color = OnlineUiKit.ACCENT_GREEN_TXT;
			}
			else
			{
				settingsAccTitleTxt.text = tr('online_account_title', 'Uli Account');
				settingsAccSubTxt.text = tr('online_account_strip_sub', 'Sign in for stats and friends');
				settingsAccSubTxt.color = OnlineUiKit.TXT_MUTED;
			}
		}
		if (curTab == 2)
			rebuildProfileSkinAvatar();
		else
			_lastSettingsIconSkin = '__DIRTY__';
		rebuildHubCharacter();
	}

	function refreshCacheLabel()
	{
		if (cacheUsageBigTxt == null && cacheBarFill == null && cacheDetailTxt == null) return;
		if (cacheDetailTxt != null)
			cacheDetailTxt.text = tr('online_cache_detail_desc', 'Recent streamed songs stay cached here and expire after 7 days.');
		#if sys
		sys.thread.Thread.create(function()
		{
			var bytes:Float = OnlineModSync.getOnlineCacheBytes();
			OnlineManager.runOnMain(function()
			{
				if (!exists || !alive) return;
				if (cacheUsageBigTxt != null)
					cacheUsageBigTxt.text = OnlineModSync.formatBytes(bytes);
				if (cacheBarFill != null)
				{
					var frac = Math.max(0.04, Math.min(1.0, bytes / (2.0 * 1024.0 * 1024.0 * 1024.0)));
					var fillW = Std.int(Math.max(12, Math.round(_cacheBarMaxW * frac)));
					cacheBarFill.scale.x = fillW / Math.max(1.0, cacheBarFill.frameWidth);
					cacheBarFill.updateHitbox();
				}
			});
		});
		#end
	}

	function refreshSyncModeDesc()
	{
		if (syncModeDescTxt == null || syncModeSeg == null) return;
		if (syncModeSeg.selectedIndex == 0)
			syncModeDescTxt.text = tr('online_sync_lite_desc', 'Only sends the exact song, stage & characters needed for this round so everyone loads in seconds.');
		else
			syncModeDescTxt.text = tr('online_sync_full_desc', 'Downloads the entire mod permanently to everyone\'s Mods folder (much larger download).');
	}

	function openSkinPicker()
	{
		PsychUIInputText.focusOn = null;
		openSubState(new OnlineCharacterSelectSubState(function(_) refreshSkinLabels()));
	}

	function showNotice(msg:String, col:Int = -1)
	{
		if (col == -1) col = OnlineUiKit.ACCENT_AMBER_TXT;
		if (noticeLabel == null) return;
		var clean = msg != null ? msg.trim() : '';
		noticeLabel.text = clean;
		noticeLabel.color = col;
		if (noticeBg != null) noticeBg.visible = (clean.length > 0);
	}

	function refreshConnectionStatus()
	{
		var ip:String = (_cachedLanIp != null && _cachedLanIp.length > 0) ? _cachedLanIp : LanDiscovery.getPrimaryLocalIp(false);
		var hasRealIp:Bool = LanDiscovery.isValidLanIpv4(ip);
		var lanCnt:Int = _lanRooms != null ? _lanRooms.length : 0;
		var cloudCnt:Int = (OnlineManager.connected && !OnlineManager.isLanMode && OnlineManager.publicRooms != null) ? OnlineManager.publicRooms.length : 0;
		var cloudConn = OnlineManager.connected && !OnlineManager.isLanMode;

		var nextDotCol:Int = OnlineUiKit.ACCENT_RED;
		var nextStatusStr:String = tr('online_offline', 'Offline');
		var nextBtnState = 2;

		if (cloudConn)
		{
			var cnt:Int = OnlineManager.serverOnlineCount > 0 ? OnlineManager.serverOnlineCount : 1;
			nextDotCol = OnlineUiKit.ACCENT_GREEN;
			nextStatusStr = tr('online_status_online_fmt', '{1} Online | {2} ms', [cnt, OnlineManager.getEffectivePingMs()]);
			nextBtnState = 0;
		}
		else if (OnlineManager.connecting)
		{
			nextDotCol = OnlineUiKit.ACCENT_AMBER;
			nextStatusStr = OnlineManager.isLanMode
				? tr('online_connecting_lan', 'Connecting LAN...')
				: tr('online_connecting', 'Connecting...');
			nextBtnState = 1;
		}
		else if (OnlineManager.isLanMode && hasRealIp)
		{
			nextDotCol = OnlineUiKit.ACCENT_GREEN;
			nextStatusStr = 'LAN | $ip';
			nextBtnState = 2;
		}

		if (_lastStatusCol != nextDotCol)
		{
			_lastStatusCol = nextDotCol;
			if (statusDot != null) statusDot.color = nextDotCol;
		}
		if (_lastStatusStr != nextStatusStr)
		{
			_lastStatusStr = nextStatusStr;
			if (statusLabel != null)
			{
				statusLabel.text = nextStatusStr;
				statusLabel.color = nextDotCol == OnlineUiKit.ACCENT_RED ? OnlineUiKit.ACCENT_RED_TXT : (nextDotCol == OnlineUiKit.ACCENT_AMBER ? OnlineUiKit.ACCENT_AMBER_TXT : OnlineUiKit.ACCENT_GREEN_TXT);
			}
		}

		if (connectBtn != null && _lastConnBtnState != nextBtnState)
		{
			_lastConnBtnState = nextBtnState;
			if (nextBtnState == 0)
			{
				connectBtn.setText(tr('online_reconnect_btn', 'Reconnect'));
				OnlineUiKit.styleMiuixSecondary(connectBtn, 12);
			}
			else if (nextBtnState == 1)
			{
				connectBtn.setText(tr('online_connecting', 'Connecting...'));
				OnlineUiKit.styleModernButton(connectBtn, OnlineUiKit.BTN_SECONDARY, OnlineUiKit.BTN_SECONDARY_HOVER, OnlineUiKit.isDarkMode ? 0x38FFFFFF : OnlineUiKit.BORDER_SUBTLE, OnlineUiKit.TXT_MUTED, 12);
			}
			else
			{
				connectBtn.setText(tr('online_connect_btn', 'Connect'));
				OnlineUiKit.styleMiuixPrimary(connectBtn, 12);
			}
		}

		// keep filter tab counters live (All (N) | friends (N) | Wi-Fi)
		if (roomsFilterSeg != null)
		{
			var friendCnt = 0;
			if (_lanRooms != null)
				for (lr in _lanRooms)
					if (lr != null && isFriendHost(lr.hostName, lr.roomId)) friendCnt++;
			if (cloudConn && OnlineManager.publicRooms != null)
				for (cr in OnlineManager.publicRooms)
					if (cr != null && isFriendHost(cr.hostName, cr.id)) friendCnt++;
			var allCnt:Int = lanCnt + cloudCnt;
			var fcSig = '$allCnt:$friendCnt:$lanCnt';
			if (_lastFilterCountsSig != fcSig)
			{
				_lastFilterCountsSig = fcSig;
				roomsFilterSeg.setLabels([
					tr('online_filter_all', 'All') + ' ($allCnt)',
					tr('online_friends_title', 'Friends') + ' ($friendCnt)',
					lanCnt > 0 ? (tr('online_filter_wifi', 'Wi-Fi') + ' ($lanCnt)') : tr('online_filter_wifi', 'Wi-Fi')
				]);
			}
		}

		var nextCloudInfo:String;
		if (OnlineManager.isLanMode)
		{
			var ipLine = hasRealIp
				? tr('online_info_local_ip', 'Local Wi-Fi Address: {1}:{2}', [ip, LanDiscovery.DEFAULT_LAN_PORT])
				: tr('online_info_no_wifi', 'No Wi-Fi or Hotspot detected on this device');
			nextCloudInfo = tr('online_lan_mode_title', 'Local Wi-Fi (LAN) Active') + '\n' + ipLine;
		}
		else if (cloudConn)
		{
			var srvTag:String = OnlineManager.hasCustomServerUrl() ? ('  •  ' + OnlineManager.getCustomServerUrl()) : '';
			nextCloudInfo = tr('online_info_ready', 'Server Ready') + srvTag + '\n' + tr('online_info_latency', 'Ping: {1} ms', [OnlineManager.getEffectivePingMs()]);
		}
		else if (OnlineManager.connecting)
		{
			nextCloudInfo = tr('online_connecting', 'Connecting...') + '\n' + tr('online_connecting_sub', 'Waiting for server response');
		}
		else
		{
			nextCloudInfo = tr('online_info_offline', 'Offline') + '\n' + tr('online_offline_sub', 'Tap Connect to join Online or switch to Wifi LAN mode.');
		}

		if (_lastCloudInfoStr != nextCloudInfo)
		{
			_lastCloudInfoStr = nextCloudInfo;
			if (cloudInfoTxt != null) cloudInfoTxt.text = nextCloudInfo;
		}
		if (switchLanBtn != null)
		{
			switchLanBtn.setText(OnlineManager.isLanMode ? tr('online_switch_global_btn', 'Change to Online mode') : tr('online_switch_lan_btn', 'Change to Wifi LAN mode'));
		}
		var showLanBtns:Bool = OnlineManager.isLanMode;
		if (serverUrlField != null) serverUrlField.visible = !showLanBtns;
		if (serverApplyBtn != null) serverApplyBtn.visible = !showLanBtns;
		if (serverDefaultBtn != null) serverDefaultBtn.visible = !showLanBtns;
		if (lanHintTxt != null) lanHintTxt.visible = !showLanBtns;
		if (copyLanIpBtn != null) copyLanIpBtn.visible = showLanBtns;
		if (lanRefreshIpBtn != null) lanRefreshIpBtn.visible = showLanBtns;
		#if windows
		if (firewallAllowBtn != null) firewallAllowBtn.visible = showLanBtns;
		#end
	}

	function getFilteredRooms():Array<{isLan:Bool, lan:LanDiscoveredRoom, cloud:OnlineRoomSummary, isFriend:Bool}>
	{
		var out:Array<{isLan:Bool, lan:LanDiscoveredRoom, cloud:OnlineRoomSummary, isFriend:Bool}> = [];
		var lanList:Array<LanDiscoveredRoom> = _lanRooms != null ? _lanRooms : [];
		var cloudList:Array<OnlineRoomSummary> = (OnlineManager.connected && !OnlineManager.isLanMode && OnlineManager.publicRooms != null)
			? OnlineManager.publicRooms
			: [];

		if (_roomFilterMode == 0 || _roomFilterMode == 2 || _roomFilterMode == 1)
		{
			for (r in lanList)
			{
				if (r == null) continue;
				var fr:Bool = isFriendHost(r.hostName, r.roomId);
				if (_roomFilterMode == 1 && !fr) continue;
				out.push({isLan: true, lan: r, cloud: null, isFriend: fr});
			}
		}
		if (_roomFilterMode == 0 || _roomFilterMode == 1)
		{
			for (r in cloudList)
			{
				if (r == null) continue;
				var fr:Bool = isFriendHost(r.hostName, r.id);
				if (_roomFilterMode == 1 && !fr) continue;
				out.push({isLan: false, lan: null, cloud: r, isFriend: fr});
			}
		}
		// friends' rooms float nicely to the top
		out.sort(function(a, b)
		{
			if (a.isFriend != b.isFriend) return a.isFriend ? -1 : 1;
			return 0;
		});
		return out;
	}

	function getUnifiedRoomCount():Int
	{
		return getFilteredRooms().length;
	}

	function rebuildUnifiedRoomList()
	{
		refreshConnectionStatus();
		if (roomsListGroup == null) return;

		var listTop:Float = _roomsPanelY + 74;
		var rowH = 82;
		var rowGap = 12;
		var maxVisible = Std.int(Math.max(3, Math.floor((_roomsPanelH - 116) / (rowH + rowGap))));

		var items = getFilteredRooms();
		var totalCount:Int = items.length;

		if (totalCount > 0)
		{
			if (_roomScroll > totalCount - maxVisible) _roomScroll = Std.int(Math.max(0, totalCount - maxVisible));
			if (_roomScroll < 0) _roomScroll = 0;
		}
		else
		{
			_roomScroll = 0;
		}

		var hasRowExtra:Bool = online.OnlineServerExt.hasRoomRowExtra();
		var sigBuf = new StringBuf();
		sigBuf.add('${OnlineUiKit.isDarkMode ? 1 : 0}|$_roomFilterMode|$_roomScroll|$totalCount|${OnlineManager.connected ? 1 : 0}|${OnlineManager.connecting ? 1 : 0}|${OnlineManager.isLanMode ? 1 : 0}|${hasRowExtra ? 1 : 0}|$_joiningLanAddr|${OnlineAvatarManager.version}|');
		for (it in items)
		{
			if (it.isLan)
			{
				var r = it.lan;
				var rv:String = r.version != null ? r.version : '';
				sigBuf.add('L:${r.roomId}:${r.roomName}:${r.hostName}:${r.song}:${r.playerCount}/${r.maxPlayers}:${r.inGame ? 1 : 0}:${r.hasPassword ? 1 : 0}:$rv:${it.isFriend ? 1 : 0};');
			}
			else
			{
				var r = it.cloud;
				var ah:String = r.hostAvatarHash != null ? r.hostAvatarHash : '';
				var rv:String = r.version != null ? r.version : '';
				sigBuf.add('C:${r.id}:${r.name}:${r.hostName}:$ah:${r.song}:${r.playerCount}/${r.maxPlayers}:${r.inGame ? 1 : 0}:${r.hasPassword ? 1 : 0}:${r.winCondition}:$rv:${it.isFriend ? 1 : 0};');
			}
		}
		var nextSig:String = sigBuf.toString();
		if (nextSig == _lastRoomListSig)
			return;
		_lastRoomListSig = nextSig;

		clearGroupDestroy(roomsListGroup);
		destroyOwnedHubGlassGfxs(_ownedRoomListGlassGfxs);
		_ownedRoomListGlassGfxs = [];

		if (totalCount == 0)
		{
			roomsEmptyGroup.visible = true;
			roomsEmptyGroup.active = true;
			if (roomsPrevBtn != null) roomsPrevBtn.visible = false;
			if (roomsNextBtn != null) roomsNextBtn.visible = false;
			if (roomsFooterTxt != null)
			{
				roomsFooterTxt.text = '';
				roomsFooterTxt.visible = false;
			}

			if (_roomFilterMode == 1)
			{
				roomsEmptyTitle.text = tr('online_empty_no_friend_rooms', 'No Friend Rooms Active');
				roomsEmptySub.text = tr('online_empty_no_friend_rooms_sub', 'None of your friends are hosting right now. Start a room and invite them!');
			}
			else if (_roomFilterMode == 2)
			{
				roomsEmptyTitle.text = tr('online_empty_no_lan', 'No Local Wi-Fi Rooms Found');
				roomsEmptySub.text = tr('online_empty_no_lan_sub', 'Create a Local Wi-Fi room or enter a Host IP in the CODE bar above.');
			}
			else if (OnlineManager.connected && !OnlineManager.isLanMode)
			{
				roomsEmptyTitle.text = tr('online_empty_no_rooms', 'No Active Rooms Right Now');
				roomsEmptySub.text = tr('online_empty_no_rooms_sub', 'Start a new match and invite friends or play publicly!');
			}
			else if (OnlineManager.connecting)
			{
				roomsEmptyTitle.text = tr('online_searching_rooms', 'Searching for Rooms...');
				roomsEmptySub.text = tr('online_empty_no_rooms_sub', 'Create a room or enter a code above.');
			}
			else
			{
				roomsEmptyTitle.text = tr('online_empty_no_lan', 'No Local Wi-Fi Rooms Found');
				roomsEmptySub.text = tr('online_empty_no_lan_sub', 'Create a room or enter a Room Code / Local IP above.');
			}
			return;
		}
		roomsEmptyGroup.visible = false;
		roomsEmptyGroup.active = false;

		var shown = 0;
		var rowW:Int = _roomsPanelW - 40;
		var rowX:Float = _roomsPanelX + 20;
		var infoX:Float = rowX + 78;
		var infoMaxW:Int = rowW - 284;

		for (idx in _roomScroll...totalCount)
		{
			if (shown >= maxVisible) break;
			var it = items[idx];
			var ry:Float = listTop + shown * (rowH + rowGap);
			var showExtraBtn = (!it.isLan && hasRowExtra);
			var extraBtnW = 82;
			var extraGap = 8;
			var extraShift:Int = showExtraBtn ? (extraBtnW + extraGap) : 0;
			var rowInfoMaxW = Std.int(Math.max(180, infoMaxW - extraShift));

			// Frosted-glass room row card (real blurred slice behind card)
			var inGame:Bool = it.isLan ? it.lan.inGame : it.cloud.inGame;
			var isRowHighlight:Bool = (shown == 0 && !inGame);
			roomsListGroup.add(makeHubGlassCard(rowX, ry, rowW, rowH, 18,
				isRowHighlight ? 0x622766D2 : 0x22FFFFFF,
				isRowHighlight ? 0x9270B2FF : 0x30FFFFFF, 1.0, isRowHighlight ? 0.14 : 0.08, false, _ownedRoomListGlassGfxs));

			var roomTitle:String = it.isLan ? it.lan.roomName : it.cloud.name;
			var hostRaw:String = it.isLan ? it.lan.hostName : it.cloud.hostName;
			var hostClean:String = cleanDisplayName(hostRaw);
			if (hostClean.length == 0) hostClean = 'Host';
			var hostAvatarHash:String = it.isLan ? null : it.cloud.hostAvatarHash;
			var songRaw:String = it.isLan ? it.lan.song : it.cloud.song;
			var songDisp:String = (songRaw != null && songRaw.trim().length > 0 && songRaw.toLowerCase() != 'no song selected')
				? songRaw.trim()
				: tr('online_in_lobby_lbl', 'In Lobby');
			var hasPass:Bool = it.isLan ? it.lan.hasPassword : it.cloud.hasPassword;
			var pCnt:Int = it.isLan ? it.lan.playerCount : it.cloud.playerCount;
			var pMax:Int = it.isLan ? it.lan.maxPlayers : it.cloud.maxPlayers;

			// host squircle avatar (50x50)
			var avCx:Float = rowX + 39;
			var avCy = ry + rowH * 0.5;
			var avRes = resolveHostAvatar(hostClean, hostAvatarHash);
			if (avRes.bmp != null)
			{
				roomsListGroup.add(OnlineAvatarManager.makeSquirclePhotoSprite(avCx, avCy, 50, avRes.bmp, avRes.tag, OnlineUiKit.BORDER_SUBTLE, OnlineUiKit.BG_CARD, camUI));
			}
			else
			{
				roomsListGroup.add(OnlineAvatarManager.makeSquircleFrame(avCx, avCy, 50, OnlineUiKit.BORDER_SUBTLE, pickAvatarColor(hostClean), camUI));
				var letter = hostClean.charAt(0).toUpperCase();
				roomsListGroup.add(MiuixUI.makeText(avCx - 25, avCy - 13, 50, letter, 20, 0xFFFFFFFF, true, CENTER, camUI));
			}

			// room title + inline status tags
			var titleClipped:String = roomTitle != null ? roomTitle.trim() : 'Room';
			if (titleClipped.length > 28) titleClipped = titleClipped.substr(0, 27) + '…';
			var titleTxt = makeHubText(infoX, ry + 15, rowInfoMaxW, titleClipped, 16, 0xFFF6F9FF, true, LEFT);
			roomsListGroup.add(titleTxt);

			var roomVerRaw:String = it.isLan ? (it.lan.version != null ? it.lan.version : '') : (it.cloud.version != null ? it.cloud.version : '');
			var verLabel:String = OnlineManager.formatVersionBadge(roomVerRaw);
			var verMismatch = !OnlineManager.isRoomVersionCompatible(roomVerRaw);

			var rawTitleW:Float = (titleTxt.textField != null && titleTxt.textField.textWidth > 0)
				? (titleTxt.textField.textWidth * Math.abs(titleTxt.scale.x))
				: (titleClipped.length * 9.6);
			var approxTitleW = Math.min(Math.max(42, rowInfoMaxW - (verMismatch ? 220 : 148)), Math.max(42, rawTitleW));
			var tagX:Float = infoX + approxTitleW + 12;

			if (it.isFriend)
			{
				var fTag = new FlxSprite(tagX, ry + 16).loadGraphic(makeHubRoomTagGraphic(60, 20, 0x383B82F6, 0x8060A5FA));
				fTag.scrollFactor.set(); fTag.cameras = [camUI]; roomsListGroup.add(fTag);
				roomsListGroup.add(makeHubText(tagX, ry + 19, 60, 'FRIEND', 9, 0xFF93C5FD, true, CENTER));
				tagX += 68;
			}
			else if (!hasPass && !it.isLan)
			{
				var pTag = new FlxSprite(tagX, ry + 16).loadGraphic(makeHubRoomTagGraphic(60, 20, 0x3422C55E, 0x804ADE80));
				pTag.scrollFactor.set(); pTag.cameras = [camUI]; roomsListGroup.add(pTag);
				roomsListGroup.add(makeHubText(tagX, ry + 19, 60, 'PUBLIC', 9, 0xFF6EE7B7, true, CENTER));
				tagX += 68;
			}
			if (verMismatch && verLabel.length > 0)
			{
				var verPillW = Std.int(Math.max(52, Math.min(96, verLabel.length * 7 + 16)));
				var vTag = new FlxSprite(tagX, ry + 16).loadGraphic(makeHubRoomTagGraphic(verPillW, 20, 0x44EF4444, 0xAAEF4444));
				vTag.scrollFactor.set(); vTag.cameras = [camUI]; roomsListGroup.add(vTag);
				roomsListGroup.add(makeHubText(tagX, ry + 19, verPillW, verLabel, 9, 0xFFFCA5A5, true, CENTER));
				tagX += verPillW + 8;
			}
			if (hasPass)
			{
				var lTag = new FlxSprite(tagX, ry + 16).loadGraphic(makeHubRoomTagGraphic(72, 20, 0x38F59E0B, 0x88FBBF24));
				lTag.scrollFactor.set(); lTag.cameras = [camUI]; roomsListGroup.add(lTag);
				roomsListGroup.add(OnlineUiKit.makeCartoonIconSprite('lock', tagX + 13, ry + 26, 13, camUI));
				roomsListGroup.add(makeHubText(tagX + 22, ry + 19, 46, tr('online_locked_short', 'Locked'), 9, 0xFFFCD34D, true, LEFT));
				tagX += 80;
			}
			if (it.isLan)
			{
				var wTag = new FlxSprite(tagX, ry + 16).loadGraphic(makeHubRoomTagGraphic(50, 20, 0x388B5CF6, 0x88A78BFA));
				wTag.scrollFactor.set(); wTag.cameras = [camUI]; roomsListGroup.add(wTag);
				roomsListGroup.add(makeHubText(tagX, ry + 19, 50, 'LAN', 9, 0xFFC4B5FD, true, CENTER));
			}

			var subParts:Array<String> = ['@' + hostClean, songDisp];
			if (!it.isLan && it.cloud.winCondition != null && it.cloud.winCondition != 'score')
				subParts.push(tr('online_competitive_tag', 'Competitive'));
			var subLine = subParts.join('  •  ');
			roomsListGroup.add(makeHubText(infoX, ry + 45, rowInfoMaxW, subLine, 12, 0xFFB0BED6, false, LEFT));

			var pPillX:Float = rowX + rowW - 188 - extraShift;
			roomsListGroup.add(makeHubGlassCard(pPillX, ry + 25, 64, 32, 12, 0x22FFFFFF, 0x34FFFFFF, 0.9, 0.05, false, _ownedRoomListGlassGfxs));
			roomsListGroup.add(makeHubText(pPillX, ry + 32, 64, '$pCnt/$pMax', 12, 0xFFF2F6FF, true, CENTER));

			var btnX:Float = rowX + rowW - 112 - extraShift;
			if (verMismatch)
			{
				var myVerLbl:String = OnlineManager.formatVersionBadge(MainMenuState.ulisegasVersion);
				var targetVerLbl:String = verLabel.length > 0 ? verLabel : '?';
				var lang:String = (ClientPrefs.data != null && ClientPrefs.data.language != null) ? ClientPrefs.data.language.toLowerCase() : '';
				var isEs:Bool = lang.startsWith('es');
				var mmTitle = isEs ? 'Version incompatible' : 'Version Mismatch';
				var mmMsg = isEs
					? 'No puedes unirte a "$roomTitle":\nLa sala usa $targetVerLbl, pero tu juego esta en $myVerLbl.'
					: 'Cannot join "$roomTitle":\nThis room is on $targetVerLbl, but your game is on $myVerLbl.';
				var mmShort = isEs
					? 'Version incompatible: sala en $targetVerLbl (tu juego: $myVerLbl)'
					: 'Version mismatch: room is on $targetVerLbl (your game: $myVerLbl)';
				var mmBtnLbl:String = targetVerLbl != '?' ? targetVerLbl : tr('online_version_mismatch_btn', 'MISMATCH');
				var mmBtn = new MiuixButton(btnX, ry + 20, 96, 42, mmBtnLbl, function()
				{
					PsychUIInputText.focusOn = null;
					FlxG.sound.play(Paths.sound('cancelMenu'), 0.65);
					showNotice(mmShort, OnlineUiKit.ACCENT_RED_TXT);
					if (subState != null) closeSubState();
					openSubState(new OnlineErrorSubState(mmTitle, mmMsg));
				}, 0x3AEF4444, 0x58EF4444, 0xFFFCA5A5, 13, 12, camUI);
				mmBtn.setGameGraphics(
					makeHubGlassGraphic(96, 42, 13, 0x3AEF4444, 0x80F87171, 1.05, 0.12, _hubBlurBackdrop, btnX, ry + 20, _ownedRoomListGlassGfxs),
					makeHubGlassGraphic(96, 42, 13, 0x58EF4444, 0xBBFCA5A5, 1.15, 0.18, _hubBlurBackdrop, btnX, ry + 20, _ownedRoomListGlassGfxs),
					0xFFFECACA, false
				);
				roomsListGroup.add(mmBtn);
			}
			else if (it.isLan)
			{
				var r = it.lan;
				var addrStr = (r.port == LanDiscovery.DEFAULT_LAN_PORT) ? r.hostIp : '${r.hostIp}:${r.port}';
				var hostAddrCopy = addrStr;
				var roomIdCopy = r.roomId;
				var roomTitleCopy = roomTitle;
				var needsPass = hasPass;
				var isJoiningThis = (_joiningLanAddr == hostAddrCopy && OnlineManager.connecting && OnlineManager.isLanMode);
				var btnLabel:String = inGame ? tr('online_in_game_badge', 'IN GAME') : (isJoiningThis ? '...' : tr('online_join_btn', 'JOIN'));
				var baseCol:Int = inGame ? OnlineUiKit.BTN_SECONDARY : (isJoiningThis ? OnlineUiKit.ACCENT_AMBER : (needsPass ? OnlineUiKit.ACCENT_BLUE : OnlineUiKit.ACCENT_GREEN));
				var hovCol:Int = inGame ? OnlineUiKit.BTN_SECONDARY_HOVER : (isJoiningThis ? OnlineUiKit.ACCENT_AMBER : (needsPass ? OnlineUiKit.ACCENT_BLUE_HOVER : OnlineUiKit.ACCENT_GREEN_HOVER));
				var txtCol:Int = inGame ? OnlineUiKit.TXT_MUTED : 0xFFFFFFFF;

				var jBtn:MiuixButton = null;
				function beginLanJoin(pass:String)
				{
					if (_joiningLanAddr.length > 0 && OnlineManager.connecting && OnlineManager.isLanMode) return;
					_cloudAutoConnectSilent = false;
					_joiningLanAddr = hostAddrCopy;
					if (jBtn != null)
					{
						jBtn.enabled = false;
						jBtn.setText('...');
						jBtn.setColors(OnlineUiKit.ACCENT_AMBER, OnlineUiKit.ACCENT_AMBER, 0xFFFFFFFF);
					}
					FlxG.sound.play(Paths.sound('confirmMenu'));
					showNotice('Connecting to LAN host $hostAddrCopy...', OnlineUiKit.ACCENT_BLUE_TXT);
					OnlineManager.connectLanAndJoin(hostAddrCopy, roomIdCopy, pass);
					OnlineManager.setJoinPromptTitle(roomTitleCopy);
					refreshConnectionStatus();
				}
				jBtn = new MiuixButton(btnX, ry + 20, 96, 42, btnLabel, function()
				{
					if (_joiningLanAddr.length > 0 && OnlineManager.connecting && OnlineManager.isLanMode) return;
					PsychUIInputText.focusOn = null;
					if (needsPass)
					{
						FlxG.sound.play(Paths.sound('scrollMenu'), 0.55);
						promptRoomPassword(roomTitleCopy, '', beginLanJoin);
					}
					else
					{
						beginLanJoin('');
					}
				}, baseCol, hovCol, txtCol, 12, 13, camUI);
				jBtn.enabled = !inGame && !isJoiningThis;
				roomsListGroup.add(jBtn);
			}
			else
			{
				var r = it.cloud;
				var codeCopy = r.id;
				var roomTitleCopy = roomTitle;
				var needsPass = hasPass;
				var btnLabel:String = inGame ? tr('online_in_game_badge', 'IN GAME') : tr('online_join_btn', 'JOIN');
				var baseCol:Int = inGame ? 0x26FFFFFF : (needsPass ? 0xD4277AF7 : 0xD4277AF7);
				var hovCol:Int = inGame ? 0x38FFFFFF : (needsPass ? 0xEB3E8BFF : 0xEB3E8BFF);
				var rimCol:Int = inGame ? 0x34FFFFFF : 0x8A93C5FD;
				var txtCol:Int = inGame ? 0xFF9AA7BD : 0xFFFFFFFF;

				var jBtn = new MiuixButton(btnX, ry + 20, 96, 42, btnLabel, function()
				{
					PsychUIInputText.focusOn = null;
					if (OnlineManager.needsCustomNickname()) { maybePromptRequiredNickname(null); return; }
					_cloudAutoConnectSilent = false;
					if (needsPass)
					{
						FlxG.sound.play(Paths.sound('scrollMenu'), 0.55);
						promptRoomPassword(roomTitleCopy, '', function(pass:String)
						{
							OnlineManager.joinRoom(codeCopy, pass);
							OnlineManager.setJoinPromptTitle(roomTitleCopy);
						});
					}
					else
					{
						FlxG.sound.play(Paths.sound('confirmMenu'));
						OnlineManager.joinRoom(codeCopy, '');
						OnlineManager.setJoinPromptTitle(roomTitleCopy);
					}
				}, baseCol, hovCol, txtCol, 13, 13, camUI);
				jBtn.setGameGraphics(
					makeHubGlassGraphic(96, 42, 13, baseCol, rimCol, 1.05, 0.14, _hubBlurBackdrop, btnX, ry + 20, _ownedRoomListGlassGfxs),
					makeHubGlassGraphic(96, 42, 13, hovCol, 0xAABFDBFE, 1.15, 0.20, _hubBlurBackdrop, btnX, ry + 20, _ownedRoomListGlassGfxs),
					txtCol, false
				);
				jBtn.enabled = !inGame;
				roomsListGroup.add(jBtn);
			}

			if (showExtraBtn && it.cloud != null)
			{
				online.OnlineServerExt.attachRoomListExtraButton(
					openSubState,
					function() persistentUpdate = false,
					showNotice,
					function() return subState != null,
					roomsListGroup,
					it.cloud.id,
					roomTitle != null ? roomTitle : it.cloud.id,
					hostClean,
					'$pCnt / $pMax',
					btnX + 96 + extraGap,
					ry,
					extraBtnW,
					camUI
				);
			}

			shown++;
		}

		var hasMore = totalCount > maxVisible;
		if (roomsPrevBtn != null) { roomsPrevBtn.visible = hasMore; roomsPrevBtn.enabled = (_roomScroll > 0); }
		if (roomsNextBtn != null) { roomsNextBtn.visible = hasMore; roomsNextBtn.enabled = (_roomScroll + maxVisible < totalCount); }
		if (roomsFooterTxt != null)
		{
			var endIdx = Std.int(Math.min(totalCount, _roomScroll + shown));
			roomsFooterTxt.visible = hasMore;
			roomsFooterTxt.text = hasMore ? '${_roomScroll + 1}-$endIdx / $totalCount' : '';
		}
	}

	function promptRoomPassword(roomTitle:String, errMsg:String, onSubmitPass:String->Void)
	{
		if (subState != null) return;
		PsychUIInputText.focusOn = null;
		persistentUpdate = false;
		openSubState(new OnlineRoomPasswordSubState(roomTitle, errMsg, onSubmitPass));
	}

	override function closeSubState()
	{
		persistentUpdate = true;
		super.closeSubState();
	}

	var _backdropBg:FlxSprite = null;
	var _backdropGrad:FlxSprite = null;
	var _lastBackdropW:Int = 0;
	var _lastBackdropH:Int = 0;
	var _statusTick:Float = 0;
	var _dbgMenuLastEnd:Float = 0.0;
	override function update(elapsed:Float)
	{
		var _dbgM0:Float = haxe.Timer.stamp();
		var _dbgMOut:Int = (_dbgMenuLastEnd > 0.0) ? Math.round((_dbgM0 - _dbgMenuLastEnd) * 1000) : 0;
		var _dbgMSup:Int = 0;
		if (FlxG.width != _lastBackdropW || FlxG.height != _lastBackdropH)
		{
			_lastBackdropW = FlxG.width;
			_lastBackdropH = FlxG.height;
			if (_backdropBg != null) WidescreenUtil.fitCoverBackground(_backdropBg);
			if (_backdropGrad != null)
			{
				_backdropGrad.setGraphicSize(FlxG.width, FlxG.height);
				_backdropGrad.updateHitbox();
				_backdropGrad.setPosition(0, 0);
			}
		}
		if (subState != null)
		{
			_wasSubStateOpen = true;
		}
		else
		{
			_wasSubStateOpen = false;
		}
		if (subState == null && PsychUIInputText.focusOn == null && ClientPrefs.data.onlineCustomSkinsPromptSeen && ClientPrefs.data.onlineTermsAccepted && OnlineManager.needsCustomNickname())
		{
			maybePromptRequiredNickname(null);
		}
		if (OnlineManager.pendingServerUpdateVersion != null && OnlineManager.pendingServerUpdateVersion.length > 0 && subState == null)
		{
			var srvVer:String = OnlineManager.pendingServerUpdateVersion;
			OnlineManager.pendingServerUpdateVersion = '';
			openSubState(new online.substates.OnlineServerUpdateSubState(srvVer));
			return;
		}
		if (_tabSwitchLockFrames > 0)
		{
			_tabSwitchLockFrames--;
			if (_tabSwitchLockFrames <= 0)
			{
				if (tabHubGroup != null) tabHubGroup.active = (curTab == 0);
				if (headerGroup != null) headerGroup.active = (curTab != 1);
				if (tabCreateGroup != null) tabCreateGroup.active = (curTab == 1);
				if (tabCreateMainGroup != null) tabCreateMainGroup.active = (curTab == 1 && !_createAdvOpen);
				if (tabSettingsGroup != null) tabSettingsGroup.active = (curTab == 2);
			}
		}

		online.competitive.CompetitiveClient.pollMainCallbacks();
		OnlineAvatarManager.poll();
		if (_lastAvatarVer != OnlineAvatarManager.version)
		{
			_lastAvatarVer = OnlineAvatarManager.version;
			rebuildHubProfileAvatar(true);
			_lastRoomListSig = '';
			rebuildUnifiedRoomList();
		}

		if (subState == null && !backend.ui.GamepadUiCursor.isActive() && (FlxG.mouse.justMoved || FlxG.mouse.justPressed))
			FlxG.mouse.visible = true;
		var _dbgMSup0:Float = haxe.Timer.stamp();
		var _prevUiBlocked:Bool = backend.ui.MiuixUI.inputBlocked;
		if (subState != null) backend.ui.MiuixUI.inputBlocked = true;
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
		_dbgMSup = Math.round((haxe.Timer.stamp() - _dbgMSup0) * 1000);

		// defer LAN scan, IP lookup and cache prune past frame 1 to avoid hitch
		if (!_deferredNetStarted)
		{
			_deferredNetStarted = true;
			#if sys
			sys.thread.Thread.create(function()
			{
				var freshIp = LanDiscovery.getPrimaryLocalIp(true);
				OnlineManager.runOnMain(function()
				{
					if (!exists || !alive) return;
					if (freshIp != null && freshIp.length > 0 && freshIp != _cachedLanIp)
					{
						_cachedLanIp = freshIp;
						refreshConnectionStatus();
					}
				});
			});
			LanDiscovery.startScanning();
			_lanRooms = LanDiscovery.getDiscoveredRooms();
			OnlineModSync.pruneStaleModCacheAsync('', function(_, _)
			{
				if (exists && alive) refreshCacheLabel();
			});
			#end
			#if windows
			LanDiscovery.checkWindowsLanFirewallAsync(function(ok:Bool)
			{
				if (!exists || !alive) return;
				_fwAllowed = ok;
				syncFirewallButtons();
			});
			#end
		}

		// live dancing BF/custom skin on unified hub (also visible behind create room dim overlay)
		if ((curTab == 0 || curTab == 1) && _hubCharActor != null && tabHubGroup != null && tabHubGroup.visible)
		{
			_hubDanceTimer += elapsed;
			if (_hubDanceTimer >= 0.56)
			{
				_hubDanceTimer = 0;
				try { _hubCharActor.dance(); } catch (_:Dynamic) {}
			}
			applyScaledAnimOffset(_hubCharActor, _hubCharGrounded);
		}

		// click zones on unified hub
		if (subState == null && _tabSwitchLockFrames <= 0 && curTab == 0 && _hubClickZones != null)
		{
			var p = MiuixUI.getPointerPos(camUI);
			for (zone in _hubClickZones)
			{
				if (zone == null) continue;
				GamepadUiCursor.registerWidget(zone.x, zone.y, zone.w, zone.h);
				var over:Bool = MiuixUI.pointInRect(p.x, p.y, zone.x, zone.y, zone.w, zone.h);
				if (zone.wasOver != over)
				{
					zone.wasOver = over;
					if (zone.bg != null)
						zone.bg.color = over ? zone.hoverCol : zone.normalCol;
				}
				if (over && MiuixUI.isPointerJustPressed() && PsychUIInputText.focusOn == null)
				{
					if (zone.onClick != null) zone.onClick();
					break;
				}
			}
		}

		// click outside create room modal card closes modal
		if (subState == null && _tabSwitchLockFrames <= 0 && curTab == 1 && !_createAdvOpen && _createModalRect != null
			&& MiuixUI.isPointerJustPressed() && PsychUIInputText.focusOn == null)
		{
			var mp = MiuixUI.getPointerPos(camUI);
			if (!MiuixUI.pointInRect(mp.x, mp.y, _createModalRect.x, _createModalRect.y, _createModalRect.w, _createModalRect.h))
			{
				FlxG.sound.play(Paths.sound('cancelMenu'), 0.5);
				switchTab(0);
			}
		}

		// subtle alive pulse on status dot (0 allocations)
		if (statusDot != null)
		{
			_pulsePhase += elapsed * 3.2;
			statusDot.alpha = 0.72 + 0.28 * Math.sin(_pulsePhase);
		}

		_statusTick += elapsed;
		if (_statusTick >= 0.5)
		{
			_statusTick = 0;
			refreshConnectionStatus();
		}

		if (curTab == 0 && subState == null)
		{
			_roomAutoRefreshTimer += elapsed;
			if (_roomAutoRefreshTimer >= 10.0)
			{
				_roomAutoRefreshTimer = 0.0;
				#if sys
				LanDiscovery.sendProbeNow();
				_lanRooms = LanDiscovery.getDiscoveredRooms();
				#end
				if (OnlineManager.connected && !OnlineManager.isLanMode)
					OnlineManager.requestRoomList();
				else
					rebuildUnifiedRoomList();
			}
		}
		else
		{
			_roomAutoRefreshTimer = 0.0;
		}

		var roomWheel:Int = MiuixUI.getPointerWheel();
		if (curTab == 0 && roomWheel != 0 && getUnifiedRoomCount() > 4)
		{
			_roomScroll -= roomWheel > 0 ? 1 : -1;
			rebuildUnifiedRoomList();
		}

		if (subState == null && PsychUIInputText.focusOn == null && !Controls.isBackSuppressed() && (controls.BACK #if android || FlxG.android.justReleased.BACK #end))
		{
			FlxG.sound.play(Paths.sound('cancelMenu'));
			if (curTab == 1 && _createAdvOpen)
				setCreateAdvOpen(false);
			else if (curTab == 1 || curTab == 2)
				switchTab(0);
			else
			{
				restoreFreakyMenuMusic();
				MainMenuState.purgeOnlineMemoryOnEnter = true;
				if (_lobbyMusicSoundCache != null)
				{
					try
					{
						@:privateAccess if (FlxG.sound.music == null || FlxG.sound.music._sound != _lobbyMusicSoundCache)
						{
							if (_lobbyMusicSoundCache.__buffer != null) Paths.disposeAudioBuffer(_lobbyMusicSoundCache.__buffer);
						}
					}
					catch (_:Dynamic) {}
					_lobbyMusicSoundCache = null;
				}
				objects.Character.clearOnlineCharSfxCache();
				MusicBeatState.switchState(new MainMenuState());
			}
		}
		var _dbgMEnd:Float = haxe.Timer.stamp();
		var _dbgMIn:Int = Math.round((_dbgMEnd - _dbgM0) * 1000);
		if (_dbgMOut >= 80 || _dbgMIn >= 50)
			OnlineManager.logFreeze('ONL:MENU_STALL', 'out=' + _dbgMOut + 'ms in=' + _dbgMIn + 'ms sup=' + _dbgMSup + ' sub=' + (subState != null) + ' tab=' + curTab);
		_dbgMenuLastEnd = _dbgMEnd;
	}

	override function destroy()
	{
		if (_hubBlurBackdrop != null) { try { _hubBlurBackdrop.dispose(); } catch (_:Dynamic) {} _hubBlurBackdrop = null; }
		_hubGlassCards = [];
		_hubGlassBtns = [];
		#if sys
		LanDiscovery.onRoomsChanged = null;
		LanDiscovery.stopScanning();
		#end
		online.OnlineServerExt.restoreOnExtUpdated(null);
		online.OnlineServerInfo.onUpdated = _prevOnServerInfoUpdated;
		OnlineManager.clearUiCallbacks();
		PsychUIInputText.focusOn = null;
		clearGroupDestroy(hubCharGroup);
		clearGroupDestroy(profileIconGroup);
		_hubCharActor = null;
		super.destroy();
		destroyOwnedHubGlassGfxs(_ownedHubGlassGfxs);
		_ownedHubGlassGfxs = [];
		destroyOwnedHubGlassGfxs(_ownedRoomListGlassGfxs);
		_ownedRoomListGlassGfxs = [];
		disposeHubOwnedKeys();
		OnlineAvatarManager.clearRuntimeCaches();
		OnlineUiKit.clearCache();
		MiuixUI.clearCache();
		#if cpp
		try
		{
			#if android
			cpp.vm.Gc.run(true);
			cpp.vm.Gc.compact();
			backend.Native.trimProcessMemory();
			#else
			cpp.vm.Gc.run(false);
			#end
		}
		catch (_:Dynamic) {}
		#end
	}
}
