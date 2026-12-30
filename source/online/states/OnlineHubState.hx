package online.states;

import backend.ClientPrefs;
import backend.MusicBeatState;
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
import online.OnlineAvatarManager;
import online.OnlineCharPreviewUtil;
import online.OnlineManager;
import online.OnlineServerInfo;
import online.OnlineUiKit;
import online.competitive.CompetitiveClient;
import online.mods.GameBananaClient;
import online.substates.ModDownloadFilesSubState;
import openfl.display.BitmapData;
import openfl.display.GradientType;
import openfl.display.Shape;
import openfl.geom.Matrix;
import states.FreeplayState;
#if sys
import sys.FileSystem;
#end

using StringTools;

/**
 * Native Miuix-styled Community Hub inside Uli Engine (no browser/webview).
 * Matches OnlineMenuState's glass surfaces, HiDpi rounded UI typography, and calm dark-slate palette.
 */
class OnlineHubState extends MusicBeatState
{
	static inline var VIEW_HOME:Int = 0;
	static inline var VIEW_CHARTS:Int = 1;
	static inline var VIEW_PLAYERS:Int = 2;
	static inline var VIEW_PROFILE:Int = 3;
	public static inline var VIEW_CHART:Int = 4;

	public static var pendingMismatchModal:{sc:Dynamic, modUrl:String, hadDifferentPort:Bool} = null;
	public static var returnFromReplay:{view:Int, username:String, chartHash:String, song:String, diff:String} = null;

	public static function consumeReplayReturnState():flixel.FlxState
	{
		var ret = returnFromReplay;
		returnFromReplay = null;
		if (ret == null) return null;
		return new OnlineHubState(ret.view, ret.username, ret.chartHash, ret.song, ret.diff);
	}

	static inline var ONLINE_PER_PAGE:Int = 16;

	// Avoid 0xFFFFFFFF (-1) because MiuixButton interprets -1 as "use default dark button".
	static inline var BTN_WHITE:Int = 0xFFF8FAFC;
	static inline var BTN_WHITE_HOV:Int = 0xFFE2E8F0;

	var _camBg:FlxCamera;
	var _camUI:FlxCamera;
	var _camModal:FlxCamera;

	var _curView:Int = VIEW_HOME;
	var _history:Array<{view:Int, username:String, chartHash:String, song:String, diff:String, mirrorUrl:String}> = [];

	// Layout metrics
	var _px:Float = 24;
	var _py:Float = 72;
	var _pw:Int = 1232;
	var _ph:Int = 628;

	// Persistent UI groups
	var _navGroup:FlxGroup;
	var _navTabBgs:Array<FlxSprite> = [];
	var _navTabTxts:Array<FlxText> = [];
	var _contentGroup:FlxGroup;
	var _modalGroup:FlxGroup;
	var _modalOpen:Bool = false;
	var _toastTxt:FlxText;
	var _toastBg:FlxSprite;
	var _toastTimer:Float = 0;
	var _statusTxt:FlxText;

	// Cached local songs set for fast "installed" badges
	static var _installedKeys:Map<String, Bool> = null;
	static var _installedScanAt:Float = -1;

	// View state: Home
	var _overviewData:Dynamic = null;
	var _overviewLoading:Bool = false;
	var _onlinePage:Int = 1;
	var _homeSearchInput:MiuixInputField = null;

	// View state: Charts
	var _chartsSearch:String = '';
	var _chartsSearchInput:MiuixInputField = null;
	var _chartsRanked:String = 'all';
	var _chartsSort:String = 'plays';
	var _chartsKeys:Int = 0;
	var _chartsPage:Int = 1;
	var _chartsData:Dynamic = null;
	var _chartsLoading:Bool = false;

	// View state: Players
	var _playersCat:String = 'all';
	var _playersPage:Int = 1;
	var _playersData:Dynamic = null;
	var _playersLoading:Bool = false;

	// View state: Player Profile
	var _profileUser:String = '';
	var _profilePage:Int = 1;
	var _profileSort:String = 'fp';
	var _profilePeriod:String = 'all';
	var _profileKeys:Int = 0;
	var _profileData:Dynamic = null;
	var _profileLoading:Bool = false;

	// View state: Chart Detail
	var _chartHash:String = '';
	var _chartSong:String = '';
	var _chartDiff:String = '';
	var _chartMirror:String = '';
	var _chartPage:Int = 1;
	var _chartPeriod:String = 'all';
	var _chartSide:String = 'all';
	var _chartSort:String = 'fp';
	var _chartKeys:Int = 0;
	var _chartData:Dynamic = null;
	var _chartLoading:Bool = false;

	// Report modal state
	var _reportReasonInput:MiuixInputField = null;
	var _reportScoreId:String = '';
	var _reportTargetLabel:String = '';

	// Avatar refresh debouncing (prevents thrashing full redraws & RAM churn)
	var _lastAvatarVer:Int = -1;
	var _avatarDirty:Bool = false;
	var _avatarDebounce:Float = 0.0;

	var _destroyed:Bool = false;
	var _prevOnFriendNotice:Bool->String->Void = null;
	var _prevOnRoomJoined:Void->Void = null;
	var _prevOnErrorMessage:String->Void = null;
	var _initialView:Int;
	var _initialUser:String;
	var _initialChartHash:String;
	var _initialSong:String;
	var _initialDiff:String;

	// Allocation-free hover & click targets (tint only, never recreate BitmapData)
	var _clickTargets:Array<{spr:FlxSprite, onClick:Void->Void}> = [];
	var _hoverTargets:Array<{spr:FlxSprite, idleRgb:Int, idleAlpha:Float, hovRgb:Int, hovAlpha:Float, isHov:Bool}> = [];

	// Reusable small white rounded graphic for row/tile hover tinting
	static var _tintRectGfx:FlxGraphic = null;

	inline static function isEs():Bool
	{
		var l:String = (ClientPrefs.data != null && ClientPrefs.data.language != null) ? ClientPrefs.data.language.toLowerCase() : '';
		return l.startsWith('es');
	}

	static final HUB_LANG_KEYS:Map<String, String> = [
		'Connection error.' => 'hub_conn_err',
		'← Back' => 'hub_back',
		'Home' => 'hub_nav_home',
		'Charts' => 'hub_nav_charts',
		'Players' => 'hub_nav_players',
		'Profile' => 'hub_nav_profile',
		'Sign in on Online Hub to view your profile.' => 'hub_signin_profile',
		'Loading...' => 'hub_loading',
		'Failed to load' => 'hub_load_fail',
		'Loading charts...' => 'hub_loading_charts',
		'Loading ranking...' => 'hub_loading_ranking',
		'Loading profile...' => 'hub_loading_profile',
		'Profile not found' => 'hub_profile_not_found',
		'Loading chart...' => 'hub_loading_chart',
		'Online Players' => 'hub_online_players',
		'Nobody online right now.' => 'hub_nobody_online',
		'Playing' => 'hub_status_playing',
		'In Room' => 'hub_status_lobby',
		'Invite friends from Online Hub to see them live here.' => 'hub_invite_hint',
		'Click any player to view stats and replays.' => 'hub_click_player_hint',
		'Search Charts' => 'hub_search_charts',
		'Find leaderboards, replays, and downloads by song, difficulty, or mod.' => 'hub_search_charts_sub',
		'Search song, diff or mod...' => 'hub_search_ph',
		'Search' => 'hub_search_btn',
		'Type a song, difficulty, or mod name and press Search.' => 'hub_search_empty',
		'Popular' => 'hub_sort_popular',
		'Recent' => 'hub_sort_recent',
		'SONG / DIFFICULTY' => 'hub_col_song_diff',
		'KEYS' => 'hub_col_keys',
		'PLAYS' => 'hub_col_plays',
		'#1 PLAYER' => 'hub_col_top_player',
		'TOP SCORE' => 'hub_col_top_score',
		'ACTIONS' => 'hub_col_actions',
		'No charts found.' => 'hub_no_charts',
		'Top Players' => 'hub_top_players',
		'All Time' => 'hub_period_all',
		'This Month' => 'hub_period_month',
		'This Week' => 'hub_period_week',
		'PLAYER' => 'hub_col_player',
		'AVG ACC' => 'hub_col_avg_acc',
		'Loading players...' => 'hub_loading_players',
		'No ranked players yet.' => 'hub_no_players',
		'Rank: ' => 'hub_rank_lbl',
		'Avg Acc: ' => 'hub_avg_acc_lbl',
		'Wins: ' => 'hub_wins_lbl',
		'Status: Playing' => 'hub_st_playing',
		'Status: In Lobby' => 'hub_st_lobby',
		'Status: Online' => 'hub_st_online',
		'Joined: ' => 'hub_joined_lbl',
		'Friends ✓' => 'hub_friends_ok',
		'Pending...' => 'hub_pending',
		'+ Add Friend' => 'hub_add_friend',
		'Sign in first.' => 'hub_signin_first',
		'Join Room' => 'hub_join_room',
		'Play Records' => 'hub_play_records',
		'Month' => 'hub_short_month',
		'Week' => 'hub_short_week',
		'Score' => 'hub_sort_score',
		'Acc' => 'hub_sort_acc',
		'All' => 'hub_filter_all',
		'SONG' => 'hub_col_song',
		'SCORE' => 'hub_col_score',
		'ACC' => 'hub_col_acc',
		'No records found.' => 'hub_no_records',
		'Installed locally' => 'hub_installed_local',
		'Not installed' => 'hub_not_installed',
		'Download Mod' => 'hub_download_mod',
		'Score: ' => 'hub_score_lbl',
		'Acc: ' => 'hub_acc_lbl',
		'Watch Replay' => 'hub_watch_replay',
		'Report' => 'hub_report',
		'Loading leaderboard...' => 'hub_loading_lb',
		'No scores submitted yet.' => 'hub_no_scores',
		'RANK' => 'hub_col_rank',
		'TIME' => 'hub_col_time',
		'Play it in Freeplay or Online to compete on the leaderboard.' => 'hub_compete_hint',
		'Page ' => 'hub_page',
		'Skin Not Installed' => 'hub_skin_missing_title',
		'Download the skin mod to watch this replay with their exact character, or watch without it.' => 'hub_skin_missing_desc',
		'This replay did not include a download link for this skin. You can still watch it without the skin.' => 'hub_skin_missing_nolink',
		'Download Skin' => 'hub_download_skin',
		'Installed! Click Watch Replay to check again.' => 'hub_skin_installed_tip',
		'Watch Without Skin' => 'hub_watch_no_skin',
		'Close' => 'hub_close',
		'Replay unavailable.' => 'hub_replay_unavail',
		'Loading replay...' => 'hub_loading_replay',
		'No download link available.' => 'hub_no_dl_link',
		'Installed: ' => 'hub_installed_prefix',
		'Link copied to clipboard.' => 'hub_link_copied',
		'Chart Not Installed' => 'hub_chart_missing_title',
		'Player: ' => 'hub_player_lbl',
		'Download the mod first to watch this replay, or submit a report below.' => 'hub_chart_missing_desc',
		'No download link is registered for this chart. You can still report the score.' => 'hub_chart_missing_nolink',
		'Report Score' => 'hub_report_score',
		'Sign in to report scores.' => 'hub_signin_report',
		'Report Score / Replay' => 'hub_report_title',
		'Write your reason (min 3 chars)' => 'hub_report_hint',
		"e.g. He's using a FP farm chart and exploits..." => 'hub_report_ph',
		'Submit Report' => 'hub_submit_report',
		'Enter a short reason (min 3 chars).' => 'hub_report_short',
		'Report submitted for review.' => 'hub_report_ok',
		'Failed to send report.' => 'hub_report_fail',
		'Cancel' => 'hub_cancel',
		'Last online: just now' => 'hub_last_now'
	];

	inline static function txt(en:String, es:String):String
	{
		var k = HUB_LANG_KEYS.get(en);
		return (k != null) ? backend.Language.getPhrase(k, en) : (isEs() ? es : en);
	}

	public function new(initialView:Int = VIEW_HOME, ?initialUser:String = '', ?initialChartHash:String = '', ?initialSong:String = '', ?initialDiff:String = '')
	{
		super();
		_initialView = initialView;
		_initialUser = initialUser != null ? initialUser.trim() : '';
		_initialChartHash = initialChartHash != null ? initialChartHash.trim() : '';
		_initialSong = initialSong != null ? initialSong.trim() : '';
		_initialDiff = initialDiff != null ? initialDiff.trim() : '';
	}

	override public function create()
	{
		if (!OnlineManager.isLanMode && !online.OnlineServerInfo.shouldShowHub())
		{
			MusicBeatState.switchState(new OnlineMenuState());
			return;
		}
		// Release leftover unused menu/lobby textures before constructing Hub UI
		Paths.clearUnusedMemory();
		MiuixUI.clearCache();

		OnlineUiKit.applyTheme(OnlineUiKit.isDarkMode);
		_camBg = new FlxCamera();
		_camBg.bgColor = OnlineUiKit.isDarkMode ? 0xFF0A0E17 : 0xFFEEF2F8;
		_camUI = new FlxCamera();
		_camUI.bgColor = 0x00000000;
		_camModal = new FlxCamera();
		_camModal.bgColor = 0x00000000;

		FlxG.cameras.reset(_camBg);
		FlxG.cameras.add(_camUI, false);
		FlxG.cameras.add(_camModal, false);
		FlxG.cameras.setDefaultDrawTarget(_camBg, true);
		_psychCameraInitialized = true;
		FlxG.mouse.visible = true;

		// Subtle backdrop matching OnlineMenuState (calm slate navy + soft glow)
		add(OnlineUiKit.makeVGradient(
			0, 0,
			FlxG.width, FlxG.height,
			OnlineUiKit.isDarkMode ? 0xFF0B0F1A : 0xFFE9EFF7,
			OnlineUiKit.isDarkMode ? 0xFF121826 : 0xFFF5F7FB,
			_camBg
		));
		add(OnlineUiKit.makeGlowOrb(-140, -160, 520, OnlineUiKit.ACCENT_BLUE, OnlineUiKit.isDarkMode ? 0.12 : 0.10, _camBg));
		add(OnlineUiKit.makeGlowOrb(FlxG.width - 380, FlxG.height - 340, 480, 0xFF1E40AF, OnlineUiKit.isDarkMode ? 0.10 : 0.08, _camBg));

		_px = 24;
		_py = 72;
		_pw = FlxG.width - 48;
		_ph = FlxG.height - 92;

		var shell = MiuixUI.makeRoundedSprite(_px, _py, _pw, _ph, surfaceShell(), 20, surfaceRim(), 1.0, _camUI);
		add(shell);

		_navGroup = new FlxGroup();
		add(_navGroup);
		buildNavBar();

		_contentGroup = new FlxGroup();
		add(_contentGroup);

		_modalGroup = new FlxGroup();
		add(_modalGroup);

		_toastBg = MiuixUI.makeRoundedSprite(FlxG.width * 0.5 - 210, FlxG.height - 56, 420, 36, OnlineUiKit.isDarkMode ? 0xF0171D2C : 0xFAFFFFFF, 18, OnlineUiKit.ACCENT_BLUE, 1.0, _camModal);
		_toastBg.visible = false;
		add(_toastBg);
		_toastTxt = makeTxt(FlxG.width * 0.5 - 196, FlxG.height - 46, 392, '', 12, textPrimary(), true, CENTER, _camModal);
		_toastTxt.visible = false;
		add(_toastTxt);

		_prevOnFriendNotice = OnlineManager.onFriendNotice;
		OnlineManager.onFriendNotice = function(ok:Bool, msg:String)
		{
			if (_destroyed) return;
			showToast(msg, ok ? OnlineUiKit.ACCENT_GREEN : OnlineUiKit.ACCENT_RED);
			if (_curView == VIEW_PROFILE && _profileUser.length > 0 && ok)
				loadProfileData(false);
		};
		_prevOnRoomJoined = OnlineManager.onRoomJoined;
		OnlineManager.onRoomJoined = function()
		{
			if (_destroyed) return;
			MusicBeatState.switchState(new OnlineRoomState());
		};
		_prevOnErrorMessage = OnlineManager.onErrorMessage;
		OnlineManager.onErrorMessage = function(msg:String)
		{
			if (_destroyed) return;
			showToast(msg != null && msg.length > 0 ? msg : txt('Connection error.', 'Error de conexión.'), OnlineUiKit.ACCENT_RED);
		};

		refreshInstalledSongsCache(false);
		_lastAvatarVer = OnlineAvatarManager.version;
		super.create();

		var mm = pendingMismatchModal;
		pendingMismatchModal = null;
		if (_initialView == VIEW_PROFILE && _initialUser.length > 0)
			openProfileView(_initialUser, false);
		else if (_initialView == VIEW_CHART && _initialChartHash.length > 0)
			openChartView(_initialChartHash, _initialSong, _initialDiff, (mm != null && mm.modUrl != null) ? mm.modUrl : '', false);
		else if (_initialView == VIEW_CHARTS)
			switchView(VIEW_CHARTS, false);
		else if (_initialView == VIEW_PLAYERS)
			switchView(VIEW_PLAYERS, false);
		else
			switchView(VIEW_HOME, false);

		if (mm != null && mm.sc != null)
			openMissingModModal(mm.sc, mm.modUrl != null ? mm.modUrl : '', mm.hadDifferentPort);
	}

	function buildNavBar()
	{
		clearGroupDestroy(_navGroup);
		_navTabBgs = [];
		_navTabTxts = [];

		var barCol = OnlineUiKit.isDarkMode ? 0xD8131825 : 0xEBFFFFFF;
		var barRim = OnlineUiKit.isDarkMode ? 0x26FFFFFF : 0x1A000000;
		_navGroup.add(MiuixUI.makeRoundedSprite(_px, 14, _pw, 48, barCol, 16, barRim, 1.0, _camUI));

		var backBtn = makePillBtn(_px + 8, 19, 92, 38, txt('← Back', '← Volver'), function()
		{
			FlxG.sound.play(Paths.sound('cancelMenu'), 0.6);
			goBack();
		}, OnlineUiKit.isDarkMode ? 0xFF1D2434 : 0xFFE2E8F0, OnlineUiKit.isDarkMode ? 0xFF283248 : 0xFFCBD5E1, textPrimary(), 11, 12);
		_navGroup.add(backBtn);

		var globeSpr = new FlxSprite(_px + 114, 25).loadGraphic(makeGlobeIconGraphic(26));
		globeSpr.antialiasing = true;
		globeSpr.scrollFactor.set();
		globeSpr.cameras = [_camUI];
		_navGroup.add(globeSpr);
		_navGroup.add(makeTxt(_px + 148, 27, 130, 'Uli Hub', 17, textPrimary(), true, LEFT, _camUI));

		var tabLabels = [
			txt('Home', 'Inicio'),
			txt('Charts', 'Canciones'),
			txt('Players', 'Jugadores'),
			txt('Profile', 'Mi Perfil')
		];
		var tabW:Int = 108;
		var tabGap:Int = 4;
		var totalTabsW:Int = tabLabels.length * tabW + (tabLabels.length - 1) * tabGap;
		var tabsX:Float = FlxG.width * 0.5 - totalTabsW * 0.5;
		_navGroup.add(MiuixUI.makeRoundedSprite(tabsX - 4, 19, totalTabsW + 8, 38, OnlineUiKit.isDarkMode ? 0xFF0E121D : 0xFFE5EAF2, 19, 0x16FFFFFF, 1.0, _camUI));

		var pillGfx = MiuixUI.getCachedRoundedGraphic(tabW, 30, 0xFFEFEFEF, 15, 0, 0, false);
		for (i in 0...tabLabels.length)
		{
			var tx:Float = tabsX + i * (tabW + tabGap);
			var idx = i;
			var bg = new FlxSprite(tx, 23).loadGraphic(pillGfx);
			bg.antialiasing = true;
			bg.active = false;
			bg.scrollFactor.set();
			bg.cameras = [_camUI];
			bg.color = OnlineUiKit.ACCENT_BLUE & 0xFFFFFF;
			bg.alpha = 0.0;
			_navGroup.add(bg);

			var t = makeTxt(tx, 30, tabW, tabLabels[i], 12, textSecondary(), true, CENTER, _camUI);
			_navGroup.add(t);
			_navTabBgs.push(bg);
			_navTabTxts.push(t);

			var tabBtn = new MiuixButton(tx, 23, tabW, 30, '', function()
			{
				PsychUIInputText.focusOn = null;
				FlxG.sound.play(Paths.sound('scrollMenu'), 0.55);
				if (idx == 3)
				{
					var me = CompetitiveClient.getCurrentUsername();
					if (OnlineManager.isLoggedIn() && me.length > 0)
						openProfileView(me, true);
					else
						showToast(txt('Sign in on Online Hub to view your profile.', 'Inicia sesión en Online Hub para ver tu perfil.'), OnlineUiKit.ACCENT_AMBER);
				}
				else
				{
					switchView(idx, true);
				}
			}, 0x00000000, OnlineUiKit.isDarkMode ? 0x1EFFFFFF : 0x12000000, 0x00000000, 15, 11, _camUI);
			_navGroup.add(tabBtn);
		}

		_statusTxt = makeTxt(_px + _pw - 252, 31, 200, '', 11, textMuted(), false, RIGHT, _camUI);
		_navGroup.add(_statusTxt);

		var refBtn = makePillBtn(_px + _pw - 44, 19, 36, 38, '', function()
		{
			FlxG.sound.play(Paths.sound('scrollMenu'), 0.55);
			refreshCurrentView();
		}, OnlineUiKit.isDarkMode ? 0xFF1D2434 : 0xFFE2E8F0, OnlineUiKit.isDarkMode ? 0xFF283248 : 0xFFCBD5E1, textPrimary(), 11, 11);
		_navGroup.add(refBtn);
		var refSpr = new FlxSprite(_px + _pw - 35, 29).loadGraphic(makeVectorIcon('refresh', 18, OnlineUiKit.isDarkMode ? 0xFFCBD5E1 : 0xFF0F172A));
		refSpr.antialiasing = true;
		refSpr.scrollFactor.set();
		refSpr.cameras = [_camUI];
		_navGroup.add(refSpr);

		updateNavHighlight();
	}

	function updateNavHighlight()
	{
		var me = CompetitiveClient.getCurrentUsername().toLowerCase();
		var activeIdx = switch (_curView) {
			case VIEW_HOME: 0;
			case VIEW_CHARTS, VIEW_CHART: 1;
			case VIEW_PLAYERS: 2;
			case VIEW_PROFILE: (_profileUser.toLowerCase() == me && me.length > 0) ? 3 : -1;
			default: 0;
		};
		for (i in 0..._navTabBgs.length)
		{
			var isAct = (i == activeIdx);
			_navTabBgs[i].color = OnlineUiKit.ACCENT_BLUE & 0xFFFFFF;
			_navTabBgs[i].alpha = isAct ? 1.0 : 0.0;
			_navTabTxts[i].color = isAct ? 0xFFF8FAFC : textSecondary();
		}
	}

	function pushHistory()
	{
		_history.push({
			view: _curView,
			username: _profileUser,
			chartHash: _chartHash,
			song: _chartSong,
			diff: _chartDiff,
			mirrorUrl: _chartMirror
		});
		if (_history.length > 20) _history.shift();
	}

	function goBack()
	{
		PsychUIInputText.focusOn = null;
		if (_modalOpen)
		{
			closeModal();
			return;
		}
		if (_history.length > 0)
		{
			var prev = _history.pop();
			_curView = prev.view;
			_profileUser = prev.username;
			_chartHash = prev.chartHash;
			_chartSong = prev.song;
			_chartDiff = prev.diff;
			_chartMirror = prev.mirrorUrl;
			updateNavHighlight();
			renderCurrentView();
			if ((_curView == VIEW_HOME && _overviewData == null)
				|| (_curView == VIEW_CHARTS && _chartsData == null)
				|| (_curView == VIEW_PLAYERS && _playersData == null)
				|| (_curView == VIEW_PROFILE && _profileData == null)
				|| (_curView == VIEW_CHART && _chartData == null))
				refreshCurrentView();
			return;
		}
		MusicBeatState.switchState(new OnlineMenuState());
	}

	function switchView(nextView:Int, recordHist:Bool = true)
	{
		if (recordHist && nextView != _curView) pushHistory();
		_curView = nextView;
		updateNavHighlight();
		renderCurrentView();
		refreshCurrentView();
	}

	function openProfileView(username:String, recordHist:Bool = true)
	{
		var clean = username != null ? username.trim() : '';
		if (clean.startsWith('@')) clean = clean.substr(1);
		if (clean.length == 0) return;
		if (recordHist) pushHistory();
		_curView = VIEW_PROFILE;
		_profileUser = clean;
		_profilePage = 1;
		_profileData = null;
		updateNavHighlight();
		renderCurrentView();
		loadProfileData(true);
	}

	function openChartView(chartHash:String, song:String, diff:String, mirrorUrl:String = '', recordHist:Bool = true)
	{
		if (chartHash == null || chartHash.trim().length == 0) return;
		if (recordHist) pushHistory();
		_curView = VIEW_CHART;
		_chartHash = chartHash.trim();
		_chartSong = song != null ? song.trim() : 'Unknown';
		_chartDiff = diff != null ? diff.trim() : 'Normal';
		_chartMirror = mirrorUrl != null ? mirrorUrl.trim() : '';
		_chartPage = 1;
		_chartData = null;
		updateNavHighlight();
		renderCurrentView();
		loadChartData(true);
	}

	function refreshCurrentView()
	{
		switch (_curView)
		{
			case VIEW_HOME: loadOverviewData(true);
			case VIEW_CHARTS: loadChartsData(true);
			case VIEW_PLAYERS: loadPlayersData(true);
			case VIEW_PROFILE: loadProfileData(true);
			case VIEW_CHART: loadChartData(true);
		}
	}

	// ===================== DATA LOADERS =====================

	function loadOverviewData(showLoading:Bool)
	{
		if (showLoading) { _overviewLoading = true; setStatus(txt('Loading...', 'Cargando...')); }
		CompetitiveClient.fetchHubOverviewAsync(function(res, err)
		{
			if (_destroyed) return;
			_overviewLoading = false;
			if (err != null || res == null)
			{
				setStatus(err != null ? err : txt('Failed to load', 'Error al cargar'));
				if (_curView == VIEW_HOME) renderCurrentView();
				return;
			}
			_overviewData = res;
			setStatus('');
			if (_curView == VIEW_HOME) renderCurrentView();
		});
	}

	function loadChartsData(showLoading:Bool)
	{
		if (_chartsSearch == null || _chartsSearch.trim().length == 0)
		{
			_chartsLoading = false;
			_chartsData = null;
			setStatus('');
			if (_curView == VIEW_CHARTS) renderCurrentView();
			return;
		}
		if (showLoading) { _chartsLoading = true; setStatus(txt('Loading charts...', 'Cargando canciones...')); }
		CompetitiveClient.fetchHubChartsAsync(_chartsSearch, 'all', _chartsKeys, _chartsSort, _chartsPage, function(res, err)
		{
			if (_destroyed) return;
			_chartsLoading = false;
			if (err != null || res == null)
			{
				setStatus(err != null ? err : txt('Failed to load', 'Error al cargar'));
				if (_curView == VIEW_CHARTS) renderCurrentView();
				return;
			}
			_chartsData = res;
			setStatus('');
			if (_curView == VIEW_CHARTS) renderCurrentView();
		});
	}

	function loadPlayersData(showLoading:Bool)
	{
		if (showLoading) { _playersLoading = true; setStatus(txt('Loading ranking...', 'Cargando ranking...')); }
		CompetitiveClient.fetchTopPlayersAsync(_playersPage, _playersCat, function(res, err)
		{
			if (_destroyed) return;
			_playersLoading = false;
			if (err != null || res == null)
			{
				setStatus(err != null ? err : txt('Failed to load', 'Error al cargar'));
				if (_curView == VIEW_PLAYERS) renderCurrentView();
				return;
			}
			_playersData = res;
			setStatus('');
			if (_curView == VIEW_PLAYERS) renderCurrentView();
		});
	}

	function loadProfileData(showLoading:Bool)
	{
		if (_profileUser.length == 0) return;
		if (showLoading) { _profileLoading = true; setStatus(txt('Loading profile...', 'Cargando perfil...')); }
		CompetitiveClient.fetchHubPlayerAsync(_profileUser, _profilePage, _profileSort, _profilePeriod, _profileKeys, function(res, err)
		{
			if (_destroyed) return;
			_profileLoading = false;
			if (err != null || res == null)
			{
				setStatus(err != null ? err : txt('Profile not found', 'Perfil no encontrado'));
				if (_curView == VIEW_PROFILE) renderCurrentView();
				return;
			}
			_profileData = res;
			setStatus('');
			if (_curView == VIEW_PROFILE) renderCurrentView();
		});
	}

	function loadChartData(showLoading:Bool)
	{
		if (_chartHash.length == 0) return;
		if (showLoading) { _chartLoading = true; setStatus(txt('Loading chart...', 'Cargando canción...')); }
		CompetitiveClient.fetchLeaderboardAsync(_chartHash, _chartPage, _chartKeys, function(res, err)
		{
			if (_destroyed) return;
			_chartLoading = false;
			if (err != null || res == null)
			{
				setStatus(err != null ? err : txt('Failed to load', 'Error al cargar'));
				if (_curView == VIEW_CHART) renderCurrentView();
				return;
			}
			_chartData = res;
			if (res.chart != null)
			{
				if (res.chart.song != null) _chartSong = Std.string(res.chart.song);
				if (res.chart.difficulty != null) _chartDiff = Std.string(res.chart.difficulty);
				if (res.chart.mirrorUrl != null && Std.string(res.chart.mirrorUrl).trim().length > 0)
					_chartMirror = Std.string(res.chart.mirrorUrl).trim();
			}
			setStatus('');
			if (_curView == VIEW_CHART) renderCurrentView();
		}, _chartPeriod, _chartSide, _chartSort);
	}

	function setStatus(msg:String)
	{
		if (_statusTxt != null) _statusTxt.text = msg != null ? msg : '';
	}

	function showToast(msg:String, accent:Int = 0xFF277AF7)
	{
		if (_destroyed || FlxG.state != this || _toastTxt == null || _toastBg == null || !_toastBg.exists || !_toastTxt.exists) return;
		var toastGfx = MiuixUI.getCachedRoundedGraphic(420, 36, OnlineUiKit.isDarkMode ? 0xF0171D2C : 0xFAFFFFFF, 18, accent, 1.5, false);
		if (toastGfx == null || !Paths.isGraphicValid(toastGfx)) return;
		_toastTxt.text = msg != null ? msg : '';
		_toastBg.loadGraphic(toastGfx);
		_toastBg.visible = true;
		_toastTxt.visible = true;
		_toastTimer = 3.0;
	}

	// ===================== VIEW RENDERERS =====================

	function renderCurrentView()
	{
		PsychUIInputText.focusOn = null;
		_chartsSearchInput = null;
		_homeSearchInput = null;
		_clickTargets = [];
		_hoverTargets = [];
		clearGroupDestroy(_contentGroup);

		switch (_curView)
		{
			case VIEW_HOME: renderHomeView();
			case VIEW_CHARTS: renderChartsView();
			case VIEW_PLAYERS: renderPlayersView();
			case VIEW_PROFILE: renderProfileView();
			case VIEW_CHART: renderChartDetailView();
		}
	}

	function renderHomeView()
	{
		var x0 = _px + 22;
		var y0 = _py + 20;
		var innerW = _pw - 44;

		var onlineCnt = _overviewData != null && _overviewData.onlineCount != null ? Std.int(_overviewData.onlineCount) : 0;

		var leftW = 476;
		var rightX = x0 + leftW + 16;
		var rightW = innerW - leftW - 16;
		var colY = y0;

		// --- Online Players card (full left column height, paginated for unlimited users) ---
		var opH = Std.int(_ph - (colY - _py) - 20);
		addCard(x0, colY, leftW, opH, 16, surfaceCard(), surfaceRim());
		_contentGroup.add(makeTxt(x0 + 18, colY + 14, 240, txt('Online Players', 'Jugadores en línea') + '  (' + onlineCnt + ')', 14, textPrimary(), true, LEFT, _camUI));

		var onlineArr:Array<Dynamic> = (_overviewData != null && Std.isOfType(_overviewData.onlinePlayers, Array)) ? cast _overviewData.onlinePlayers : [];
		var totalOpPages = Std.int(Math.max(1, Math.ceil(onlineArr.length / ONLINE_PER_PAGE)));
		if (_onlinePage > totalOpPages) _onlinePage = totalOpPages;
		if (_onlinePage < 1) _onlinePage = 1;

		if (totalOpPages > 1)
		{
			var pxR = x0 + leftW - 122;
			_contentGroup.add(makePillBtn(pxR, colY + 11, 28, 24, '<', function()
			{
				if (_onlinePage > 1) { _onlinePage--; renderCurrentView(); }
			}, surfaceInset(), surfaceHover(), textPrimary(), 8, 11));
			_contentGroup.add(makeTxt(pxR + 30, colY + 15, 44, '$_onlinePage/$totalOpPages', 10, textMuted(), true, CENTER, _camUI));
			_contentGroup.add(makePillBtn(pxR + 76, colY + 11, 28, 24, '>', function()
			{
				if (_onlinePage < totalOpPages) { _onlinePage++; renderCurrentView(); }
			}, surfaceInset(), surfaceHover(), textPrimary(), 8, 11));
		}

		if (_overviewLoading && _overviewData == null)
		{
			_contentGroup.add(makeTxt(x0, colY + 118, leftW, txt('Loading...', 'Cargando...'), 13, textMuted(), false, CENTER, _camUI));
		}
		else if (onlineArr.length == 0)
		{
			_contentGroup.add(makeTxt(x0, colY + 118, leftW, txt('Nobody online right now.', 'Nadie conectado ahora mismo.'), 12, textMuted(), false, CENTER, _camUI));
		}
		else
		{
			var startIdx = (_onlinePage - 1) * ONLINE_PER_PAGE;
			var endIdx = Std.int(Math.min(onlineArr.length, startIdx + ONLINE_PER_PAGE));
			var countOnPage = endIdx - startIdx;
			var cols = 4;
			var cellW = 104;
			var cellH = 98;
			var gridX = x0 + 20;
			var gridY = colY + 50;
			for (j in 0...countOnPage)
			{
				var p = onlineArr[startIdx + j];
				var gx = gridX + (j % cols) * (cellW + 6);
				var gy = gridY + Std.int(j / cols) * (cellH + 8);
				var uname = Std.string(p.username != null ? p.username : '');
				var stStr = Std.string(p.status != null ? p.status : 'online');
				var ringCol = (stStr == 'ingame') ? OnlineUiKit.ACCENT_AMBER : ((stStr == 'lobby') ? OnlineUiKit.ACCENT_BLUE : OnlineUiKit.ACCENT_GREEN);
				var isBan = p.banned == true;

				addHoverTile(gx, gy, cellW, cellH, 0x1E2536, 0.0, 0xFFFFFF, 0.07, function()
				{
					FlxG.sound.play(Paths.sound('scrollMenu'), 0.55);
					openProfileView(uname, true);
				});
				addSquircleAvatar(gx + cellW * 0.5, gy + 33, 56, uname, Std.string(p.avatarHash != null ? p.avatarHash : ''), ringCol);
				var nameCol = isBan ? 0xFFFCA5A5 : ((Std.string(p.role) == 'admin') ? 0xFFFCD34D : textPrimary());
				_contentGroup.add(makeTxt(gx - 2, gy + 66, cellW + 4, shorten(uname, 11), 11, nameCol, true, CENTER, _camUI));
				var sub = isBan ? 'BANNED' : ((stStr == 'ingame') ? txt('Playing', 'Jugando') : ((stStr == 'lobby') ? txt('In Room', 'En sala') : ''));
				if (sub.length > 0)
					_contentGroup.add(makeTxt(gx - 2, gy + 82, cellW + 4, sub, 9, isBan ? 0xFFEF4444 : textMuted(), isBan, CENTER, _camUI));
			}

			if (countOnPage <= 2)
			{
				_contentGroup.add(makeTxt(x0 + 18, colY + opH - 36, leftW - 36,
					onlineArr.length == 1
						? txt('Invite friends from Online Hub to see them live here.', 'Invita amigos desde Online Hub para verlos aquí.')
						: txt('Click any player to view stats and replays.', 'Haz clic en un jugador para ver su perfil y replays.'),
					10, textMuted(), false, LEFT, _camUI));
			}
		}

		// Right column: Chart Search card (compact, no Quick Browse clutter)
		var recH = 188;
		addCard(rightX, colY, rightW, recH, 16, surfaceCard(), surfaceRim());
		_contentGroup.add(makeTxt(rightX + 26, colY + 26, rightW - 52, txt('Search Charts', 'Buscar canciones'), 20, textPrimary(), true, LEFT, _camUI));
		_contentGroup.add(makeTxt(rightX + 26, colY + 56, rightW - 52, txt('Find leaderboards, replays, and downloads by song, difficulty, or mod.', 'Busca rankings, replays y descargas por canción, dificultad o mod.'), 12, textMuted(), false, LEFT, _camUI));

		var sbY = colY + 104;
		var sbBtnW = 104;
		var sbInW = rightW - 52 - sbBtnW - 10;
		_homeSearchInput = new MiuixInputField(rightX + 26, sbY, sbInW, 42, _chartsSearch, txt('Search song, diff or mod...', 'Buscar canción o dificultad...'), 13, _camUI);
		_contentGroup.add(_homeSearchInput);
		_contentGroup.add(makePillBtn(rightX + 26 + sbInW + 10, sbY, sbBtnW, 42, txt('Search', 'Buscar'), function()
		{
			if (_homeSearchInput != null) _chartsSearch = _homeSearchInput.text.trim();
			_chartsPage = 1;
			switchView(VIEW_CHARTS, true);
		}, OnlineUiKit.ACCENT_BLUE, OnlineUiKit.ACCENT_BLUE_HOVER, BTN_WHITE, 12, 12));
	}

	function renderChartsView()
	{
		var x0 = _px + 22;
		var y0 = _py + 18;
		var innerW = _pw - 44;
		var hasQuery = (_chartsSearch != null && _chartsSearch.trim().length > 0);

		_contentGroup.add(makeTxt(x0, y0 + 7, 160, txt('Charts', 'Canciones'), 20, textPrimary(), true, LEFT, _camUI));

		_chartsSearchInput = new MiuixInputField(x0 + 160, y0, 420, 36, _chartsSearch, txt('Search song, diff or mod...', 'Buscar canción o dificultad...'), 12, _camUI);
		_contentGroup.add(_chartsSearchInput);
		_contentGroup.add(makePillBtn(x0 + 588, y0, 88, 36, txt('Search', 'Buscar'), function()
		{
			if (_chartsSearchInput != null) _chartsSearch = _chartsSearchInput.text.trim();
			_chartsPage = 1;
			loadChartsData(true);
		}, OnlineUiKit.ACCENT_BLUE, OnlineUiKit.ACCENT_BLUE_HOVER, BTN_WHITE, 10, 11));

		if (!hasQuery)
		{
			_contentGroup.add(makeTxt(x0, y0 + 240, innerW, txt('Type a song, difficulty, or mod name and press Search.', 'Escribe una canción, dificultad o mod y pulsa Buscar.'), 14, textMuted(), false, CENTER, _camUI));
			return;
		}

		var sOpts = [{k: 'plays', l: txt('Popular', 'Populares')}, {k: 'recent', l: txt('Recent', 'Recientes')}, {k: 'name', l: 'A-Z'}];
		var sx = x0 + innerW - 246;
		for (opt in sOpts)
		{
			var isAct = (_chartsSort == opt.k);
			var capK = opt.k;
			_contentGroup.add(makePillBtn(sx, y0 + 4, 78, 28, opt.l, function()
			{
				_chartsSort = capK;
				_chartsPage = 1;
				loadChartsData(true);
			}, isAct ? OnlineUiKit.ACCENT_BLUE : surfaceInset(), isAct ? OnlineUiKit.ACCENT_BLUE_HOVER : surfaceHover(), isAct ? BTN_WHITE : textPrimary(), 14, 11));
			sx += 84;
		}

		var thY = y0 + 52;
		_contentGroup.add(makeTxt(x0 + 16, thY, 370, txt('SONG / DIFFICULTY', 'CANCIÓN / DIFICULTAD'), 10, textMuted(), true, LEFT, _camUI));
		_contentGroup.add(makeTxt(x0 + 412, thY, 64, txt('KEYS', 'TECLAS'), 10, textMuted(), true, CENTER, _camUI));
		_contentGroup.add(makeTxt(x0 + 490, thY, 74, txt('PLAYS', 'PARTIDAS'), 10, textMuted(), true, CENTER, _camUI));
		_contentGroup.add(makeTxt(x0 + 584, thY, 210, txt('#1 PLAYER', '#1 JUGADOR'), 10, textMuted(), true, LEFT, _camUI));
		_contentGroup.add(makeTxt(x0 + 808, thY, 150, txt('TOP SCORE', 'MEJOR PUNTAJE'), 10, textMuted(), true, RIGHT, _camUI));
		_contentGroup.add(makeTxt(x0 + innerW - 132, thY, 120, txt('ACTIONS', 'ACCIONES'), 10, textMuted(), true, RIGHT, _camUI));

		var list:Array<Dynamic> = (_chartsData != null && Std.isOfType(_chartsData.charts, Array)) ? cast _chartsData.charts : [];
		if (_chartsLoading && _chartsData == null)
		{
			_contentGroup.add(makeTxt(x0, y0 + 250, innerW, txt('Loading charts...', 'Cargando canciones...'), 13, textMuted(), false, CENTER, _camUI));
		}
		else if (list.length == 0)
		{
			_contentGroup.add(makeTxt(x0, y0 + 250, innerW, txt('No charts found.', 'No se encontraron canciones.'), 13, textMuted(), false, CENTER, _camUI));
		}
		else
		{
			var maxRows = Std.int(Math.min(11, list.length));
			for (i in 0...maxRows)
			{
				var ch = list[i];
				var ry = thY + 20 + i * 44;
				var cHash = Std.string(ch.chartHash != null ? ch.chartHash : '');
				var cSong = Std.string(ch.song != null ? ch.song : 'Unknown');
				var cDiff = Std.string(ch.difficulty != null ? ch.difficulty : 'Normal');
				var cKeys = ch.keys != null ? Std.int(ch.keys) : 4;
				var cMirror = Std.string(ch.mirrorUrl != null ? ch.mirrorUrl : '');
				var cRanked = ch.ranked == true;
				var cPlays = ch.playCount != null ? Std.int(ch.playCount) : 0;
				var topP = Std.string(ch.topPlayer != null ? ch.topPlayer : '');
				var topAv = Std.string(ch.topAvatarHash != null ? ch.topAvatarHash : '');
				var topBan = ch.topBanned == true;
				var topScoreId = Std.string(ch.topScoreId != null ? ch.topScoreId : '');
				var topHasRep = ch.topHasReplay == true;
				var isInst = isSongInstalledLocally(cSong);

				addHoverRow(x0, ry, innerW, 40, rowBg(i), OnlineUiKit.isDarkMode ? 0x263047 : 0xDCE3EE, function()
				{
					FlxG.sound.play(Paths.sound('scrollMenu'), 0.5);
					openChartView(cHash, cSong, cDiff, cMirror, true);
				});

				_contentGroup.add(OnlineUiKit.makeDot(x0 + 14, ry + 16, 7, cRanked ? OnlineUiKit.ACCENT_GREEN : 0xFF64748B, _camUI));
				_contentGroup.add(makeTxt(x0 + 28, ry + 11, 368, shorten(cSong, 28) + '  ·  ' + cDiff, 12, textPrimary(), true, LEFT, _camUI));

				var kp = MiuixUI.makeRoundedSprite(x0 + 424, ry + 10, 40, 20, surfaceInset(), 10, 0, 0, _camUI);
				_contentGroup.add(kp);
				_contentGroup.add(makeTxt(x0 + 424, ry + 13, 40, '${cKeys}K', 10, textSecondary(), true, CENTER, _camUI));

				_contentGroup.add(makeTxt(x0 + 490, ry + 12, 74, Std.string(cPlays), 12, textSecondary(), true, CENTER, _camUI));

				if (topP.length > 0)
				{
					addSquircleAvatar(x0 + 596, ry + 20, 24, topP, topAv, topBan ? 0xFFEF4444 : 0x28FFFFFF);
					makeHoverTextLink(x0 + 614, ry + 11, 146, shorten(topP, 14), 12, topBan ? 0xFFFCA5A5 : textPrimary(), function()
					{
						openProfileView(topP, true);
					});
					if (topBan) addBannedBadge(x0 + 732, ry + 12);
					var topFP = ch.topFP != null ? formatNum(ch.topFP) : '0';
					_contentGroup.add(makeTxt(x0 + 808, ry + 12, 150, formatNum(ch.topScore) + ' · ' + topFP + ' FP', 11, textSecondary(), true, RIGHT, _camUI));
				}
				else
				{
					_contentGroup.add(makeTxt(x0 + 584, ry + 12, 180, '—', 12, textMuted(), false, LEFT, _camUI));
				}

				var actX = x0 + innerW - 118;
				if (cMirror.length > 0)
				{
					addIconBtn(actX, ry + 6, 28, 28, 'link', isInst ? 0xFF60A5FA : 0xFF38BDF8, function()
					{
						openModDownload(cMirror, cSong);
					});
				}
				if (topHasRep && topScoreId.length > 0)
				{
					addIconBtn(actX + 34, ry + 6, 28, 28, 'eye', isInst ? textPrimary() : 0xFFFBBF24, function()
					{
						watchReplayFlow({
							id: topScoreId,
							chartHash: cHash,
							song: cSong,
							difficulty: cDiff,
							player: topP,
							score: ch.topScore,
							accuracy: ch.topAcc,
							points: ch.topFP,
							keys: cKeys,
							modUrl: cMirror,
							hasReplay: true
						});
					});
				}
				_contentGroup.add(makePillBtn(actX + 68, ry + 7, 42, 26, '>', function()
				{
					openChartView(cHash, cSong, cDiff, cMirror, true);
				}, surfaceInset(), surfaceHover(), textPrimary(), 9, 11));
			}
		}

		var total = (_chartsData != null && _chartsData.total != null) ? Std.int(_chartsData.total) : 0;
		var pageSize = (_chartsData != null && _chartsData.pageSize != null) ? Std.int(_chartsData.pageSize) : 14;
		var maxPages = Std.int(Math.max(1, Math.ceil(total / pageSize)));
		renderPagination(x0, _py + _ph - 42, innerW, _chartsPage, maxPages, function(np)
		{
			_chartsPage = np;
			loadChartsData(true);
		});
	}

	function renderPlayersView()
	{
		var x0 = _px + 22;
		var y0 = _py + 18;
		var innerW = _pw - 44;

		_contentGroup.add(makeTxt(x0, y0 + 5, 300, txt('Top Players', 'Mejores Jugadores'), 20, textPrimary(), true, LEFT, _camUI));

		var cats = [{k: 'all', l: txt('All Time', 'Histórico')}, {k: 'month', l: txt('This Month', 'Este mes')}, {k: 'week', l: txt('This Week', 'Esta semana')}];
		var cx = x0 + innerW - 318;
		for (opt in cats)
		{
			var isAct = (_playersCat == opt.k);
			var capK = opt.k;
			_contentGroup.add(makePillBtn(cx, y0 + 4, 100, 30, opt.l, function()
			{
				_playersCat = capK;
				_playersPage = 1;
				loadPlayersData(true);
			}, isAct ? OnlineUiKit.ACCENT_BLUE : surfaceInset(), isAct ? OnlineUiKit.ACCENT_BLUE_HOVER : surfaceHover(), isAct ? BTN_WHITE : textPrimary(), 15, 11));
			cx += 108;
		}

		var thY = y0 + 52;
		_contentGroup.add(makeTxt(x0 + 18, thY, 48, '#', 10, textMuted(), true, CENTER, _camUI));
		_contentGroup.add(makeTxt(x0 + 82, thY, 340, txt('PLAYER', 'JUGADOR'), 10, textMuted(), true, LEFT, _camUI));
		_contentGroup.add(makeTxt(x0 + innerW - 360, thY, 90, txt('PLAYS', 'PARTIDAS'), 10, textMuted(), true, RIGHT, _camUI));
		_contentGroup.add(makeTxt(x0 + innerW - 240, thY, 100, txt('AVG ACC', 'PREC. PROM.'), 10, textMuted(), true, RIGHT, _camUI));
		_contentGroup.add(makeTxt(x0 + innerW - 120, thY, 100, 'FP', 10, textMuted(), true, RIGHT, _camUI));

		var list:Array<Dynamic> = (_playersData != null && Std.isOfType(_playersData.players, Array)) ? cast _playersData.players : [];
		if (_playersLoading && _playersData == null)
		{
			_contentGroup.add(makeTxt(x0, y0 + 250, innerW, txt('Loading players...', 'Cargando jugadores...'), 13, textMuted(), false, CENTER, _camUI));
		}
		else if (list.length == 0)
		{
			_contentGroup.add(makeTxt(x0, y0 + 250, innerW, txt('No ranked players yet.', 'Aún no hay jugadores rankeados.'), 13, textMuted(), false, CENTER, _camUI));
		}
		else
		{
			var maxRows = Std.int(Math.min(11, list.length));
			for (i in 0...maxRows)
			{
				var p = list[i];
				var ry = thY + 20 + i * 44;
				var rk = p.rank != null ? Std.int(p.rank) : ((_playersPage - 1) * 25 + i + 1);
				var uname = Std.string(p.player != null ? p.player : (p.username != null ? p.username : ''));
				var avHash = Std.string(p.avatarHash != null ? p.avatarHash : '');
				var isBan = p.banned == true;
				var fp = p.totalPoints != null ? p.totalPoints : (p.points != null ? p.points : 0);
				var acc = p.avgAccuracy != null ? Std.parseFloat(Std.string(p.avgAccuracy)) : 0.0;
				var plays = p.plays != null ? Std.int(p.plays) : 0;

				var rkCol = (rk == 1) ? 0xFFF59E0B : ((rk == 2) ? 0xFF64748B : ((rk == 3) ? 0xFFB45309 : surfaceInset()));
				addHoverRow(x0, ry, innerW, 40, rowBg(i), OnlineUiKit.isDarkMode ? 0x263047 : 0xDCE3EE, function()
				{
					FlxG.sound.play(Paths.sound('scrollMenu'), 0.55);
					openProfileView(uname, true);
				});

				_contentGroup.add(MiuixUI.makeRoundedSprite(x0 + 18, ry + 8, 42, 24, rkCol, 12, 0, 0, _camUI));
				_contentGroup.add(makeTxt(x0 + 18, ry + 12, 42, Std.string(rk), 11, rk <= 3 ? BTN_WHITE : textPrimary(), true, CENTER, _camUI));

				addSquircleAvatar(x0 + 88, ry + 20, 28, uname, avHash, isBan ? 0xFFEF4444 : (rk == 1 ? 0xFFF59E0B : 0x28FFFFFF));
				_contentGroup.add(makeTxt(x0 + 114, ry + 11, 240, uname, 13, isBan ? 0xFFFCA5A5 : (rk == 1 ? 0xFFFCD34D : textPrimary()), true, LEFT, _camUI));
				if (isBan) addBannedBadge(x0 + 290, ry + 12);

				_contentGroup.add(makeTxt(x0 + innerW - 360, ry + 12, 90, Std.string(plays), 12, textMuted(), false, RIGHT, _camUI));
				_contentGroup.add(makeTxt(x0 + innerW - 240, ry + 12, 100, formatAcc(acc), 12, OnlineUiKit.ACCENT_GREEN_TXT, true, RIGHT, _camUI));
				_contentGroup.add(makeTxt(x0 + innerW - 120, ry + 11, 100, formatNum(fp) + ' FP', 13, 0xFF93C5FD, true, RIGHT, _camUI));
			}
		}

		var total = (_playersData != null && _playersData.total != null) ? Std.int(_playersData.total) : 0;
		var maxPages = Std.int(Math.max(1, Math.ceil(total / 25)));
		renderPagination(x0, _py + _ph - 42, innerW, _playersPage, maxPages, function(np)
		{
			_playersPage = np;
			loadPlayersData(true);
		});
	}

	function renderProfileView()
	{
		var x0 = _px + 22;
		var y0 = _py + 20;
		var innerW = _pw - 44;

		var sideW = 248;
		var mainX = x0 + sideW + 18;
		var mainW = innerW - sideW - 18;
		var cardH = _ph - 40;

		addCard(x0, y0, sideW, cardH, 16, surfaceCard(), surfaceRim());
		var prof:Dynamic = (_profileData != null) ? _profileData.profile : null;
		var uname = (prof != null && prof.username != null) ? Std.string(prof.username) : _profileUser;
		var isAdmin = (prof != null && Std.string(prof.role) == 'admin');
		var isBan = (prof != null && prof.banned == true);
		var avHash = (prof != null && prof.avatarHash != null) ? Std.string(prof.avatarHash) : '';
		var stStr = (prof != null && prof.status != null) ? Std.string(prof.status) : 'offline';
		var ringCol = isBan ? 0xFFEF4444 : ((stStr == 'ingame') ? OnlineUiKit.ACCENT_AMBER : ((stStr == 'lobby') ? OnlineUiKit.ACCENT_BLUE : ((stStr == 'online') ? OnlineUiKit.ACCENT_GREEN : 0xFF475569)));

		addSquircleAvatar(x0 + sideW * 0.5, y0 + 72, 104, uname, avHash, ringCol);

		_contentGroup.add(makeTxt(x0 + 12, y0 + 134, sideW - 24, uname, 18, isBan ? 0xFFFCA5A5 : textPrimary(), true, CENTER, _camUI));
		var cursorY:Float = y0 + 162;
		if (isBan)
		{
			addBannedBadge(x0 + sideW * 0.5 - 30, cursorY);
			cursorY += 26;
		}
		else if (isAdmin)
		{
			var badge = MiuixUI.makeRoundedSprite(x0 + sideW * 0.5 - 34, cursorY, 68, 18, OnlineUiKit.ACCENT_AMBER_BG, 9, OnlineUiKit.ACCENT_AMBER, 1.0, _camUI);
			_contentGroup.add(badge);
			_contentGroup.add(makeTxt(x0 + sideW * 0.5 - 34, cursorY + 2, 68, 'ADMIN', 9, OnlineUiKit.ACCENT_AMBER_TXT, true, CENTER, _camUI));
			cursorY += 26;
		}

		var rankNum = (prof != null && prof.globalRank != null) ? Std.int(prof.globalRank) : 0;
		var fpNum = (prof != null && prof.globalFP != null) ? prof.globalFP : 0;
		var avgAcc = (prof != null && prof.avgAccuracy != null) ? Std.parseFloat(Std.string(prof.avgAccuracy)) : 0.0;
		var agoSec = (prof != null && prof.lastSeenAgoSec != null) ? Std.int(prof.lastSeenAgoSec) : 0;
		var createdMs = (prof != null && prof.createdAt != null) ? Std.parseFloat(Std.string(prof.createdAt)) : 0.0;
		var wins = (prof != null && prof.wins != null) ? Std.int(prof.wins) : 0;
		var matches = (prof != null && prof.matches != null) ? Std.int(prof.matches) : 0;
		var bio = (prof != null && prof.bio != null) ? Std.string(prof.bio).trim() : '';

		var rows = [
			txt('Rank: ', 'Rango: ') + (rankNum > 0 ? '#' + rankNum : '—'),
			'FP: ' + formatNum(fpNum),
			txt('Avg Acc: ', 'Prec. prom.: ') + (avgAcc > 0 ? formatAcc(avgAcc) : '—'),
			txt('Wins: ', 'Victorias: ') + '$wins / $matches',
			(stStr == 'offline') ? formatLastSeen(agoSec) : (stStr == 'ingame' ? txt('Status: Playing', 'Estado: Jugando') : (stStr == 'lobby' ? txt('Status: In Lobby', 'Estado: En sala') : txt('Status: Online', 'Estado: En línea'))),
			txt('Joined: ', 'Registro: ') + formatDateShort(createdMs)
		];
		for (r in rows)
		{
			_contentGroup.add(makeTxt(x0 + 18, cursorY, sideW - 36, r, 11, textSecondary(), false, LEFT, _camUI));
			cursorY += 22;
		}
		if (bio.length > 0)
		{
			cursorY += 8;
			_contentGroup.add(MiuixUI.makeRoundedSprite(x0 + 14, cursorY, sideW - 28, 72, surfaceInset(), 10, 0, 0, _camUI));
			_contentGroup.add(makeTxt(x0 + 24, cursorY + 8, sideW - 48, shorten(bio, 110), 11, textMuted(), false, LEFT, _camUI));
		}

		var btnY:Float = y0 + cardH - 52;
		var myName = CompetitiveClient.getCurrentUsername().toLowerCase();
		var hasJoinBtn = false;
		if (prof != null && uname.toLowerCase() != myName && !isBan)
		{
			var isFriend = prof.isFriend == true;
			var pOut = prof.hasPendingOut == true;
			var fLbl = isFriend ? txt('Friends ✓', 'Amigos ✓') : (pOut ? txt('Pending...', 'Pendiente...') : txt('+ Add Friend', '+ Añadir amigo'));
			_contentGroup.add(makePillBtn(x0 + 18, btnY, sideW - 36, 36, fLbl, function()
			{
				if (!OnlineManager.isLoggedIn()) { showToast(txt('Sign in first.', 'Inicia sesión primero.'), OnlineUiKit.ACCENT_AMBER); return; }
				if (!isFriend && !pOut) OnlineManager.sendFriendRequest(uname);
			}, isFriend ? OnlineUiKit.ACCENT_GREEN_BG : OnlineUiKit.ACCENT_BLUE, isFriend ? OnlineUiKit.ACCENT_GREEN_BG : OnlineUiKit.ACCENT_BLUE_HOVER, isFriend ? OnlineUiKit.ACCENT_GREEN_TXT : BTN_WHITE, 12, 12));

			if (stStr == 'lobby' && prof.roomId != null && Std.string(prof.roomId).length > 0 && prof.hasPassword != true)
			{
				hasJoinBtn = true;
				var rId = Std.string(prof.roomId);
				_contentGroup.add(makePillBtn(x0 + 18, btnY - 44, sideW - 36, 34, txt('Join Room', 'Unirse a sala'), function()
				{
					OnlineManager.joinRoom(rId, '');
				}, OnlineUiKit.ACCENT_GREEN, OnlineUiKit.ACCENT_GREEN_HOVER, BTN_WHITE, 12, 11));
			}
		}
		if (prof != null && prof.actions != null && Std.isOfType(prof.actions, Array))
		{
			var actY:Float = hasJoinBtn ? (btnY - 88) : (btnY - 44);
			var actCount = 0;
			for (rawAct in (cast prof.actions : Array<Dynamic>))
			{
				if (actCount >= 3) break;
				var btn = OnlineServerInfo.parseCustomButton(rawAct);
				if (btn == null) continue;
				var capBtn = btn;
				var bgCol = btn.danger == true ? 0xFFDC2626 : OnlineUiKit.ACCENT_BLUE;
				var hovCol = btn.danger == true ? 0xFFEF4444 : OnlineUiKit.ACCENT_BLUE_HOVER;
				_contentGroup.add(makePillBtn(x0 + 18, actY, sideW - 36, 32, btn.label, function()
				{
					OnlineServerInfo.executeButton(
						capBtn,
						function(t) { showToast(t, OnlineUiKit.ACCENT_BLUE); },
						null,
						function(ok, msg, _)
						{
							if (ok)
							{
								showToast(msg.length > 0 ? msg : txt('Done.', 'Listo.'), OnlineUiKit.ACCENT_GREEN);
								loadProfileData(false);
							}
							else
								showToast(msg.length > 0 ? msg : txt('Action failed.', 'Error en la acción.'), OnlineUiKit.ACCENT_RED);
						},
						openSubState
					);
				}, bgCol, hovCol, BTN_WHITE, 12, 11));
				actY -= 38;
				actCount++;
			}
		}

		// Right panel: Play Records
		addCard(mainX, y0, mainW, cardH, 16, surfaceCard(), surfaceRim());
		_contentGroup.add(makeTxt(mainX + 20, y0 + 15, 300, txt('Play Records', 'Historial de partidas'), 17, textPrimary(), true, LEFT, _camUI));

		var fy = y0 + 50;
		var pOpts = [{k: 'all', l: txt('All Time', 'Todo')}, {k: 'month', l: txt('Month', 'Mes')}, {k: 'week', l: txt('Week', 'Semana')}];
		var fx = mainX + 20;
		for (opt in pOpts)
		{
			var isAct = (_profilePeriod == opt.k);
			var capK = opt.k;
			_contentGroup.add(makePillBtn(fx, fy, 70, 26, opt.l, function()
			{
				_profilePeriod = capK;
				_profilePage = 1;
				loadProfileData(true);
			}, isAct ? OnlineUiKit.ACCENT_BLUE : surfaceInset(), isAct ? OnlineUiKit.ACCENT_BLUE_HOVER : surfaceHover(), isAct ? BTN_WHITE : textPrimary(), 13, 10));
			fx += 76;
		}
		var sOpts = [{k: 'fp', l: 'FP'}, {k: 'score', l: txt('Score', 'Puntos')}, {k: 'acc', l: txt('Acc', 'Prec.')}, {k: 'recent', l: txt('Recent', 'Reciente')}];
		fx += 14;
		for (opt in sOpts)
		{
			var isAct = (_profileSort == opt.k);
			var capK = opt.k;
			_contentGroup.add(makePillBtn(fx, fy, 68, 26, opt.l, function()
			{
				_profileSort = capK;
				_profilePage = 1;
				loadProfileData(true);
			}, isAct ? OnlineUiKit.ACCENT_BLUE : surfaceInset(), isAct ? OnlineUiKit.ACCENT_BLUE_HOVER : surfaceHover(), isAct ? BTN_WHITE : textPrimary(), 13, 10));
			fx += 74;
		}
		var kOpts = [{k: 0, l: txt('All', 'Todas')}, {k: 4, l: '4K'}, {k: 6, l: '6K'}, {k: 9, l: '9K'}];
		fx = mainX + mainW - 236;
		for (opt in kOpts)
		{
			var isAct = (_profileKeys == opt.k);
			var capK = opt.k;
			_contentGroup.add(makePillBtn(fx, fy, 50, 26, opt.l, function()
			{
				_profileKeys = capK;
				_profilePage = 1;
				loadProfileData(true);
			}, isAct ? OnlineUiKit.ACCENT_GREEN : surfaceInset(), isAct ? OnlineUiKit.ACCENT_GREEN_HOVER : surfaceHover(), isAct ? BTN_WHITE : textPrimary(), 13, 10));
			fx += 56;
		}

		var thY = fy + 38;
		_contentGroup.add(makeTxt(mainX + 20, thY, 360, txt('SONG', 'CANCIÓN'), 10, textMuted(), true, LEFT, _camUI));
		_contentGroup.add(makeTxt(mainX + mainW - 268, thY, 88, txt('SCORE', 'PUNTOS'), 10, textMuted(), true, RIGHT, _camUI));
		_contentGroup.add(makeTxt(mainX + mainW - 170, thY, 72, txt('ACC', 'PREC.'), 10, textMuted(), true, RIGHT, _camUI));
		_contentGroup.add(makeTxt(mainX + mainW - 88, thY, 64, 'FP', 10, textMuted(), true, RIGHT, _camUI));

		var scList:Array<Dynamic> = (_profileData != null && Std.isOfType(_profileData.scores, Array)) ? cast _profileData.scores : [];
		if (_profileLoading && _profileData == null)
		{
			_contentGroup.add(makeTxt(mainX, y0 + 250, mainW, txt('Loading profile...', 'Cargando perfil...'), 13, textMuted(), false, CENTER, _camUI));
		}
		else if (scList.length == 0)
		{
			_contentGroup.add(makeTxt(mainX, y0 + 250, mainW, txt('No records found.', 'Sin partidas registradas.'), 13, textMuted(), false, CENTER, _camUI));
		}
		else
		{
			var maxRows = Std.int(Math.min(11, scList.length));
			for (i in 0...maxRows)
			{
				addProfileScoreRow(mainX + 12, thY + 18 + i * 38, mainW - 24, scList[i], i);
			}
		}

		var totalS = (_profileData != null && _profileData.totalScores != null) ? Std.int(_profileData.totalScores) : 0;
		var pageSz = (_profileData != null && _profileData.pageSize != null) ? Std.int(_profileData.pageSize) : 15;
		var maxPages = Std.int(Math.max(1, Math.ceil(totalS / pageSz)));
		renderPagination(mainX + 12, y0 + cardH - 42, mainW - 24, _profilePage, maxPages, function(np)
		{
			_profilePage = np;
			loadProfileData(true);
		});
	}

	function renderChartDetailView()
	{
		var x0 = _px + 22;
		var y0 = _py + 20;
		var innerW = _pw - 44;

		var ranked = (_chartData != null && _chartData.ranked == true);
		var scores:Array<Dynamic> = (_chartData != null && Std.isOfType(_chartData.scores, Array)) ? cast _chartData.scores : [];
		var isInst = isSongInstalledLocally(_chartSong);

		// Header row: Title + metadata badges + Download Mod CTA
		_contentGroup.add(makeTxt(x0, y0, 680, shorten(_chartSong, 40), 24, textPrimary(), true, LEFT, _camUI));
		var metaLine = _chartDiff + '  ·  ' + (isInst ? txt('Installed locally', 'Instalado localmente') : txt('Not installed', 'No instalado'));
		_contentGroup.add(makeTxt(x0, y0 + 32, 560, metaLine, 11, isInst ? OnlineUiKit.ACCENT_GREEN_TXT : 0xFFFBBF24, true, LEFT, _camUI));

		_contentGroup.add(MiuixUI.makeRoundedSprite(x0 + innerW - 280, y0 + 8, 92, 28, ranked ? OnlineUiKit.ACCENT_GREEN_BG : surfaceInset(), 14, ranked ? OnlineUiKit.ACCENT_GREEN : surfaceRim(), 1.0, _camUI));
		_contentGroup.add(makeTxt(x0 + innerW - 280, y0 + 15, 92, ranked ? 'RANKED' : 'UNRANKED', 10, ranked ? OnlineUiKit.ACCENT_GREEN_TXT : textMuted(), true, CENTER, _camUI));

		if (_chartMirror.length > 0)
		{
			_contentGroup.add(makePillBtn(x0 + innerW - 176, y0 + 4, 176, 36, txt('Download Mod', 'Descargar Mod'), function()
			{
				openModDownload(_chartMirror, _chartSong);
			}, OnlineUiKit.ACCENT_BLUE, OnlineUiKit.ACCENT_BLUE_HOVER, BTN_WHITE, 12, 12));
		}

		// Elevated #1 Spotlight Card (sleek slate glass + gold left bar instead of flat red brick)
		var heroY = y0 + 62;
		var heroH = 98;
		addCard(x0, heroY, innerW, heroH, 16, OnlineUiKit.isDarkMode ? 0xD81A2133 : 0xFFF8FAFC, OnlineUiKit.isDarkMode ? 0x40F59E0B : 0x55D97706);
		_contentGroup.add(MiuixUI.makeRoundedSprite(x0 + 12, heroY + 18, 4, heroH - 36, 0xFFF59E0B, 2, 0, 0, _camUI));

		if (scores.length > 0)
		{
			var top = scores[0];
			var topUser = Std.string(top.player != null ? top.player : '');
			var topAv = Std.string(top.avatarHash != null ? top.avatarHash : '');
			var topBan = top.banned == true;
			var topScore = formatNum(top.score);
			var topFP = formatNum(top.points);
			var topAcc = formatAcc(top.accuracy != null ? Std.parseFloat(Std.string(top.accuracy)) : 0);
			var topAgo = formatTimeAgo(top.submittedAt != null ? Std.parseFloat(Std.string(top.submittedAt)) : 0);

			addSquircleAvatar(x0 + 62, heroY + heroH * 0.5, 68, topUser, topAv, topBan ? 0xFFEF4444 : 0xFFF59E0B);
			_contentGroup.add(makeTxt(x0 + 112, heroY + 16, 40, '#1', 18, 0xFFF59E0B, true, LEFT, _camUI));
			makeHoverTextLink(x0 + 150, heroY + 16, 360, topUser, 18, topBan ? 0xFFFCA5A5 : textPrimary(), function()
			{
				openProfileView(topUser, true);
			});
			if (topBan) addBannedBadge(x0 + 156 + Math.min(280, topUser.length * 11), heroY + 20);

			_contentGroup.add(makeTxt(x0 + 112, heroY + 46, 520,
				txt('Score: ', 'Puntos: ') + topScore + '   ·   ' + topFP + ' FP   ·   ' + txt('Acc: ', 'Prec.: ') + topAcc,
				12, textSecondary(), true, LEFT, _camUI));
			_contentGroup.add(makeTxt(x0 + 112, heroY + 68, 520,
				topAgo + (top.opponentMode == true ? '   ·   Opponent side' : '   ·   BF side'),
				10, textMuted(), false, LEFT, _camUI));

			if (top.hasReplay == true)
			{
				var wrX = x0 + innerW - 310;
				_contentGroup.add(makePillBtn(wrX, heroY + 30, 166, 38, '   ' + txt('Watch Replay', 'Ver Replay'), function()
				{
					watchReplayFlow(top);
				}, BTN_WHITE, BTN_WHITE_HOV, 0xFF0F172A, 12, 12));
				var pSpr = new FlxSprite(wrX + 20, heroY + 41).loadGraphic(makeVectorIcon('play', 16, 0xFF0F172A));
				pSpr.antialiasing = true;
				pSpr.scrollFactor.set();
				pSpr.cameras = [_camUI];
				_contentGroup.add(pSpr);
			}
			_contentGroup.add(makePillBtn(x0 + innerW - 132, heroY + 30, 112, 38, txt('Report', 'Reportar'), function()
			{
				openReportModal(Std.string(top.id), _chartSong + ' - @' + topUser);
			}, OnlineUiKit.isDarkMode ? 0x38EF4444 : 0xFFFEE2E2, 0xAAEF4444, OnlineUiKit.isDarkMode ? 0xFFFCA5A5 : 0xFFB91C1C, 12, 12));
		}
		else
		{
			_contentGroup.add(makeTxt(x0, heroY + 38, innerW, _chartLoading ? txt('Loading leaderboard...', 'Cargando tabla...') : txt('No scores submitted yet.', 'Aún no hay puntajes.'), 14, textMuted(), true, CENTER, _camUI));
		}

		// Ranking table container
		var tableY = heroY + heroH + 14;
		var tableH = Std.int(_ph - (tableY - _py) - 56);
		addCard(x0, tableY, innerW, tableH, 16, surfaceCard(), surfaceRim());

		var thY = tableY + 14;
		_contentGroup.add(makeTxt(x0 + 18, thY, 64, txt('RANK', 'PUESTO'), 10, textMuted(), true, LEFT, _camUI));
		_contentGroup.add(makeTxt(x0 + 88, thY, 320, txt('PLAYER', 'JUGADOR'), 10, textMuted(), true, LEFT, _camUI));
		_contentGroup.add(makeTxt(x0 + innerW - 394, thY, 94, txt('SCORE', 'PUNTOS'), 10, textMuted(), true, RIGHT, _camUI));
		_contentGroup.add(makeTxt(x0 + innerW - 290, thY, 74, txt('ACC', 'PREC.'), 10, textMuted(), true, RIGHT, _camUI));
		_contentGroup.add(makeTxt(x0 + innerW - 208, thY, 54, 'FP', 10, textMuted(), true, RIGHT, _camUI));
		_contentGroup.add(makeTxt(x0 + innerW - 144, thY, 126, txt('TIME', 'HACE'), 10, textMuted(), true, RIGHT, _camUI));

		var maxRows = Std.int(Math.min(7, scores.length));
		for (i in 0...maxRows)
		{
			var sc = scores[i];
			var ry = thY + 20 + i * 38;
			var rk = (_chartPage - 1) * 20 + i + 1;
			var pName = Std.string(sc.player != null ? sc.player : '');
			var pAv = Std.string(sc.avatarHash != null ? sc.avatarHash : '');
			var pBan = sc.banned == true;
			var scId = Std.string(sc.id != null ? sc.id : '');
			var mUrl = Std.string(sc.modUrl != null && Std.string(sc.modUrl).length > 0 ? sc.modUrl : _chartMirror);

			addCard(x0 + 12, ry, innerW - 24, 34, 8, rowBg(i), 0x10FFFFFF);
			_contentGroup.add(makeTxt(x0 + 22, ry + 9, 54, '#$rk', 11, rk == 1 ? 0xFFFCD34D : textSecondary(), true, LEFT, _camUI));
			addSquircleAvatar(x0 + 96, ry + 17, 22, pName, pAv, pBan ? 0xFFEF4444 : 0x20FFFFFF);
			makeHoverTextLink(x0 + 114, ry + 8, 250, pName + (sc.opponentMode == true ? ' · OPP' : ''), 12, pBan ? 0xFFFCA5A5 : textPrimary(), function()
			{
				openProfileView(pName, true);
			});
			if (pBan) addBannedBadge(x0 + 300, ry + 9);

			var icX = x0 + innerW - 504;
			if (sc.actions != null && Std.isOfType(sc.actions, Array))
			{
				var ax = icX - 46;
				var aCnt = 0;
				for (rawAct in (cast sc.actions : Array<Dynamic>))
				{
					if (aCnt >= 2) break;
					var btn = OnlineServerInfo.parseCustomButton(rawAct);
					if (btn == null) continue;
					var capBtn = btn;
					_contentGroup.add(makePillBtn(ax, ry + 5, 42, 24, shorten(btn.label, 5), function()
					{
						OnlineServerInfo.executeButton(
							capBtn,
							function(t) { showToast(t, OnlineUiKit.ACCENT_BLUE); },
							null,
							function(ok, msg, _)
							{
								if (ok)
								{
									showToast(msg.length > 0 ? msg : txt('Done.', 'Listo.'), OnlineUiKit.ACCENT_GREEN);
									loadChartData(false);
								}
								else
									showToast(msg.length > 0 ? msg : txt('Action failed.', 'Error en la acción.'), OnlineUiKit.ACCENT_RED);
							},
							openSubState
						);
					}, btn.danger == true ? 0xFFDC2626 : OnlineUiKit.ACCENT_BLUE, btn.danger == true ? 0xFFEF4444 : OnlineUiKit.ACCENT_BLUE_HOVER, BTN_WHITE, 7, 10));
					ax -= 46;
					aCnt++;
				}
			}
			if (mUrl.length > 0)
				addIconBtn(icX, ry + 4, 26, 26, 'link', 0xFF60A5FA, function() { openModDownload(mUrl, _chartSong); });
			if (sc.hasReplay == true)
				addIconBtn(icX + 32, ry + 4, 26, 26, 'eye', isInst ? textPrimary() : 0xFFFBBF24, function() { watchReplayFlow(sc); });
			addIconBtn(icX + 64, ry + 4, 26, 26, 'flag', 0xFFFCA5A5, function() { openReportModal(scId, _chartSong + ' - @' + pName); });

			_contentGroup.add(makeTxt(x0 + innerW - 394, ry + 9, 94, formatNum(sc.score), 11, textPrimary(), true, RIGHT, _camUI));
			_contentGroup.add(makeTxt(x0 + innerW - 290, ry + 9, 74, formatAcc(sc.accuracy != null ? Std.parseFloat(Std.string(sc.accuracy)) : 0), 11, OnlineUiKit.ACCENT_GREEN_TXT, true, RIGHT, _camUI));
			_contentGroup.add(makeTxt(x0 + innerW - 208, ry + 9, 54, formatNum(sc.points), 11, 0xFF93C5FD, true, RIGHT, _camUI));
			_contentGroup.add(makeTxt(x0 + innerW - 144, ry + 9, 126, formatTimeAgo(sc.submittedAt != null ? Std.parseFloat(Std.string(sc.submittedAt)) : 0), 10, textMuted(), false, RIGHT, _camUI));
		}

		// Friendly footer message when leaderboard is sparse (avoids huge dead black void)
		if (scores.length > 0 && scores.length <= 2)
		{
			var emptyY = thY + 34 + scores.length * 38 + 26;
			if (emptyY + 60 < tableY + tableH)
			{
				_contentGroup.add(makeTxt(x0 + 24, emptyY, innerW - 48,
					backend.Language.getPhrase('hub_few_scores', 'Only {1} score(s) recorded on this chart so far.', [scores.length]),
					12, textMuted(), true, CENTER, _camUI));
				_contentGroup.add(makeTxt(x0 + 24, emptyY + 22, innerW - 48,
					txt('Play it in Freeplay or Online to compete on the leaderboard.', 'Juégala en Freeplay u Online para entrar en la tabla.'),
					11, textMuted(), false, CENTER, _camUI));
			}
		}

		// Bottom filters + pagination
		var botY = _py + _ph - 42;
		var pOpts = [{k: 'all', l: txt('All Time', 'Todo')}, {k: 'month', l: txt('Month', 'Mes')}, {k: 'week', l: txt('Week', 'Semana')}];
		var bx = x0;
		for (opt in pOpts)
		{
			var isAct = (_chartPeriod == opt.k);
			var capK = opt.k;
			_contentGroup.add(makePillBtn(bx, botY, 72, 28, opt.l, function()
			{
				_chartPeriod = capK;
				_chartPage = 1;
				loadChartData(true);
			}, isAct ? OnlineUiKit.ACCENT_BLUE : surfaceInset(), isAct ? OnlineUiKit.ACCENT_BLUE_HOVER : surfaceHover(), isAct ? BTN_WHITE : textPrimary(), 13, 10));
			bx += 78;
		}
		var sideOpts = [{k: 'all', l: txt('All', 'Todos')}, {k: 'bf', l: 'BF'}, {k: 'dad', l: 'OPP'}];
		bx += 12;
		for (opt in sideOpts)
		{
			var isAct = (_chartSide == opt.k);
			var capK = opt.k;
			_contentGroup.add(makePillBtn(bx, botY, 54, 28, opt.l, function()
			{
				_chartSide = capK;
				_chartPage = 1;
				loadChartData(true);
			}, isAct ? OnlineUiKit.ACCENT_BLUE : surfaceInset(), isAct ? OnlineUiKit.ACCENT_BLUE_HOVER : surfaceHover(), isAct ? BTN_WHITE : textPrimary(), 13, 10));
			bx += 60;
		}
		var total = (_chartData != null && _chartData.total != null) ? Std.int(_chartData.total) : 0;
		var maxPages = Std.int(Math.max(1, Math.ceil(total / 20)));
		renderPagination(x0 + innerW - 260, botY, 260, _chartPage, maxPages, function(np)
		{
			_chartPage = np;
			loadChartData(true);
		});
	}

	function addScoreMiniRow(x:Float, y:Float, w:Int, sc:Dynamic, idx:Int)
	{
		var cHash = Std.string(sc.chartHash != null ? sc.chartHash : '');
		var sName = Std.string(sc.song != null ? sc.song : 'Unknown');
		var sDiff = Std.string(sc.difficulty != null ? sc.difficulty : 'Normal');
		var pName = Std.string(sc.player != null ? sc.player : '');
		var pAv = Std.string(sc.avatarHash != null ? sc.avatarHash : '');
		var pBan = sc.banned == true;
		var mUrl = Std.string(sc.modUrl != null ? sc.modUrl : '');
		var isInst = isSongInstalledLocally(sName);

		addCard(x, y, w, 34, 8, rowBg(idx), 0x10FFFFFF);
		makeHoverTextLink(x + 10, y + 9, 206, shorten(sName, 18) + ' · ' + sDiff, 11, textPrimary(), function()
		{
			openChartView(cHash, sName, sDiff, mUrl, true);
		});

		addSquircleAvatar(x + 224, y + 17, 20, pName, pAv, pBan ? 0xFFEF4444 : 0x20FFFFFF);
		makeHoverTextLink(x + 239, y + 9, 98, shorten(pName, pBan ? 7 : 11), 11, pBan ? 0xFFFCA5A5 : textSecondary(), function()
		{
			openProfileView(pName, true);
		});
		if (pBan) addBannedBadge(x + 294, y + 9);

		if (mUrl.length > 0)
			addIconBtn(x + w - 268, y + 5, 24, 24, 'link', 0xFF60A5FA, function() { openModDownload(mUrl, sName); });
		if (sc.hasReplay == true)
			addIconBtn(x + w - 240, y + 5, 24, 24, 'eye', isInst ? textPrimary() : 0xFFFBBF24, function() { watchReplayFlow(sc); });

		_contentGroup.add(makeTxt(x + w - 210, y + 10, 68, formatNum(sc.score), 11, textPrimary(), true, RIGHT, _camUI));
		_contentGroup.add(makeTxt(x + w - 138, y + 10, 54, formatAcc(sc.accuracy != null ? Std.parseFloat(Std.string(sc.accuracy)) : 0), 11, OnlineUiKit.ACCENT_GREEN_TXT, true, RIGHT, _camUI));
		_contentGroup.add(makeTxt(x + w - 78, y + 10, 38, formatNum(sc.points), 11, 0xFF93C5FD, true, RIGHT, _camUI));
		addIconBtn(x + w - 32, y + 5, 24, 24, 'flag', 0xFFFCA5A5, function() { openReportModal(Std.string(sc.id), sName + ' - @' + pName); });
	}

	function addProfileScoreRow(x:Float, y:Float, w:Int, sc:Dynamic, idx:Int)
	{
		var cHash = Std.string(sc.chartHash != null ? sc.chartHash : '');
		var sName = Std.string(sc.song != null ? sc.song : 'Unknown');
		var sDiff = Std.string(sc.difficulty != null ? sc.difficulty : 'Normal');
		var mUrl = Std.string(sc.modUrl != null ? sc.modUrl : '');
		var scId = Std.string(sc.id != null ? sc.id : '');
		var isInst = isSongInstalledLocally(sName);
		var sideTag = (sc.opponentMode == true) ? ' · OPP' : '';

		addCard(x, y, w, 34, 8, rowBg(idx), 0x10FFFFFF);
		makeHoverTextLink(x + 12, y + 8, 420, shorten(sName, 30) + '  ' + sDiff + sideTag, 12, textPrimary(), function()
		{
			openChartView(cHash, sName, sDiff, mUrl, true);
		});

		var icX = x + w - 380;
		if (sc.actions != null && Std.isOfType(sc.actions, Array))
		{
			var ax = icX - 46;
			var aCnt = 0;
			for (rawAct in (cast sc.actions : Array<Dynamic>))
			{
				if (aCnt >= 2) break;
				var btn = OnlineServerInfo.parseCustomButton(rawAct);
				if (btn == null) continue;
				var capBtn = btn;
				_contentGroup.add(makePillBtn(ax, y + 5, 42, 24, shorten(btn.label, 5), function()
				{
					OnlineServerInfo.executeButton(
						capBtn,
						function(t) { showToast(t, OnlineUiKit.ACCENT_BLUE); },
						null,
						function(ok, msg, _)
						{
							if (ok)
							{
								showToast(msg.length > 0 ? msg : txt('Done.', 'Listo.'), OnlineUiKit.ACCENT_GREEN);
								loadProfileData(false);
							}
							else
								showToast(msg.length > 0 ? msg : txt('Action failed.', 'Error en la acción.'), OnlineUiKit.ACCENT_RED);
						},
						openSubState
					);
				}, btn.danger == true ? 0xFFDC2626 : OnlineUiKit.ACCENT_BLUE, btn.danger == true ? 0xFFEF4444 : OnlineUiKit.ACCENT_BLUE_HOVER, BTN_WHITE, 7, 10));
				ax -= 46;
				aCnt++;
			}
		}
		if (mUrl.length > 0)
			addIconBtn(icX, y + 5, 24, 24, 'link', 0xFF60A5FA, function() { openModDownload(mUrl, sName); });
		if (sc.hasReplay == true)
			addIconBtn(icX + 32, y + 5, 24, 24, 'eye', isInst ? textPrimary() : 0xFFFBBF24, function() { watchReplayFlow(sc); });
		addIconBtn(icX + 64, y + 5, 24, 24, 'flag', 0xFFFCA5A5, function() { openReportModal(scId, sName + ' - @' + _profileUser); });

		_contentGroup.add(makeTxt(x + w - 268, y + 9, 88, formatNum(sc.score), 11, textPrimary(), true, RIGHT, _camUI));
		_contentGroup.add(makeTxt(x + w - 170, y + 9, 72, formatAcc(sc.accuracy != null ? Std.parseFloat(Std.string(sc.accuracy)) : 0), 11, OnlineUiKit.ACCENT_GREEN_TXT, true, RIGHT, _camUI));
		_contentGroup.add(makeTxt(x + w - 88, y + 9, 64, formatNum(sc.points), 11, 0xFF93C5FD, true, RIGHT, _camUI));
	}

	function renderPagination(x:Float, y:Float, w:Int, page:Int, maxPages:Int, onPage:Int->Void)
	{
		var cx = x + w * 0.5;
		_contentGroup.add(makePillBtn(cx - 122, y, 66, 28, '< Prev', function()
		{
			if (page > 1) onPage(page - 1);
		}, page > 1 ? surfaceInset() : 0x22000000, surfaceHover(), page > 1 ? textPrimary() : textMuted(), 12, 10));
		_contentGroup.add(makeTxt(cx - 52, y + 7, 104, txt('Page ', 'Pág. ') + '$page / $maxPages', 11, textSecondary(), true, CENTER, _camUI));
		_contentGroup.add(makePillBtn(cx + 56, y, 66, 28, 'Next >', function()
		{
			if (page < maxPages) onPage(page + 1);
		}, page < maxPages ? surfaceInset() : 0x22000000, surfaceHover(), page < maxPages ? textPrimary() : textMuted(), 12, 10));
	}

	// ===================== ACTIONS: REPLAY, DOWNLOAD, REPORT =====================

	function launchHubReplay(sc:Dynamic, rep:Dynamic, ?modUrl:String = '')
	{
		if (sc == null || rep == null) return;
		var sName = Std.string(sc.song != null ? sc.song : 'Unknown');
		var sDiff = Std.string(sc.difficulty != null ? sc.difficulty : 'Normal');
		var cHash = Std.string(sc.chartHash != null ? sc.chartHash : '');
		var mUrl = (modUrl != null && modUrl.trim().length > 0) ? modUrl.trim() : Std.string(sc.modUrl != null ? sc.modUrl : '');
		if (mUrl.length == 0 && _chartMirror.length > 0 && cHash == _chartHash) mUrl = _chartMirror;
		FreeplayState.currentCategory = null;
		FreeplayState.currentModFilter = null;
		FreeplayState.favoritesOnly = false;
		FreeplayState.onlineSelectMode = false;
		returnFromReplay = {
			view: _curView,
			username: _profileUser != null ? _profileUser : '',
			chartHash: _chartHash.length > 0 ? _chartHash : cHash,
			song: _chartSong.length > 0 ? _chartSong : sName,
			diff: _chartDiff.length > 0 ? _chartDiff : sDiff
		};
		FreeplayState.pendingHubReplay = {
			song: sName,
			difficulty: sDiff,
			chartHash: cHash,
			replay: rep,
			modUrl: mUrl,
			scoreObj: sc
		};
		MusicBeatState.switchState(new FreeplayState());
	}

	function openMissingSkinModal(sc:Dynamic, rep:Dynamic, skinName:String, skinUrl:String)
	{
		clearModal();
		_modalOpen = true;
		var sName = Std.string(sc.song != null ? sc.song : 'Unknown');
		var pName = Std.string(sc.player != null ? sc.player : (rep != null && rep.player != null ? rep.player : 'Player'));

		_modalGroup.add(OnlineUiKit.makeModalBackdrop(0xB8000000, 1.0, _camModal));
		var mw = 520;
		var mh = 258;
		var mx = FlxG.width * 0.5 - mw * 0.5;
		var my = FlxG.height * 0.5 - mh * 0.5;
		_modalGroup.add(MiuixUI.makeRoundedSprite(mx, my, mw, mh, OnlineUiKit.isDarkMode ? 0xF4151A28 : 0xFAFFFFFF, 20, 0x38FFFFFF, 1.0, _camModal));
		_modalGroup.add(makeTxt(mx + 28, my + 24, mw - 56, txt('Skin Not Installed', 'Skin no instalada'), 18, textPrimary(), true, LEFT, _camModal));
		_modalGroup.add(makeTxt(mx + 28, my + 56, mw - 56, skinName + '  ·  ' + pName, 13, 0xFF93C5FD, true, LEFT, _camModal));

		var hasLink = (skinUrl != null && skinUrl.trim().length > 0);
		var msg = hasLink
			? txt('Download the skin mod to watch this replay with their exact character, or watch without it.', 'Descarga el mod de la skin para ver el replay con ese personaje, o reprodúcelo sin ella.')
			: txt('This replay did not include a download link for this skin. You can still watch it without the skin.', 'Este replay no guardó enlace para esta skin. Igual puedes verlo sin ella.');
		_modalGroup.add(makeTxt(mx + 28, my + 92, mw - 56, msg, 12, textSecondary(), false, LEFT, _camModal));

		var by = my + mh - 58;
		if (hasLink)
		{
			_modalGroup.add(makeModalBtn(mx + 28, by, 162, 38, txt('Download Skin', 'Descargar Skin'), function()
			{
				closeModal();
				openModDownload(skinUrl, skinName, function(_installed:String)
				{
					#if sys
					OnlineCharPreviewUtil.invalidateSkinSourceCache();
					if (OnlineCharPreviewUtil.findSkinSourceAnywhere(skinName, '') != null)
						launchHubReplay(sc, rep);
					else
						showToast(txt('Installed! Click Watch Replay to check again.', 'Instalado. Pulsa ver replay de nuevo.'), OnlineUiKit.ACCENT_GREEN);
					#end
				});
			}, OnlineUiKit.ACCENT_BLUE, OnlineUiKit.ACCENT_BLUE_HOVER, BTN_WHITE));
		}
		_modalGroup.add(makeModalBtn(mx + (hasLink ? 200 : 28), by, 178, 38, txt('Watch Without Skin', 'Ver sin skin'), function()
		{
			closeModal();
			launchHubReplay(sc, rep);
		}, surfaceInset(), surfaceHover(), textPrimary()));
		_modalGroup.add(makeModalBtn(mx + mw - 118, by, 90, 38, txt('Close', 'Cerrar'), closeModal, surfaceInset(), surfaceHover(), textPrimary()));
	}

	function watchReplayFlow(sc:Dynamic)
	{
		if (sc == null) return;
		var sName = Std.string(sc.song != null ? sc.song : 'Unknown');
		var cHash = Std.string(sc.chartHash != null ? sc.chartHash : '');
		var scId = Std.string(sc.id != null ? sc.id : '');
		var mUrl = Std.string(sc.modUrl != null ? sc.modUrl : '');
		if (mUrl.length == 0 && _chartMirror.length > 0 && cHash == _chartHash) mUrl = _chartMirror;

		if (!isSongInstalledLocally(sName))
		{
			openMissingModModal(sc, mUrl);
			return;
		}
		if (scId.length == 0)
		{
			showToast(txt('Replay unavailable.', 'Replay no disponible.'), OnlineUiKit.ACCENT_AMBER);
			return;
		}
		showToast(txt('Loading replay...', 'Cargando replay...'), OnlineUiKit.ACCENT_BLUE);
		CompetitiveClient.fetchReplayAsync(scId, function(rep, err)
		{
			if (_destroyed) return;
			if (err != null || rep == null)
			{
				showToast(err != null ? err : txt('Replay unavailable.', 'Replay no disponible.'), OnlineUiKit.ACCENT_RED);
				return;
			}
			var rSkin:String = (rep.skin != null) ? Std.string(rep.skin).trim() : '';
			var rSkinUrl:String = '';
			if (rep.skin_mod_url != null) rSkinUrl = Std.string(rep.skin_mod_url).trim();
			if (rSkinUrl.length == 0 && rep.skinModUrl != null) rSkinUrl = Std.string(rep.skinModUrl).trim();
			#if sys
			if (rSkin.length > 0)
			{
				OnlineCharPreviewUtil.invalidateSkinSourceCache();
				if (OnlineCharPreviewUtil.findSkinSourceAnywhere(rSkin, '') == null)
				{
					openMissingSkinModal(sc, rep, rSkin, rSkinUrl);
					return;
				}
			}
			#end
			launchHubReplay(sc, rep);
		});
	}

	function openModDownload(rawUrl:String, title:String, ?onDone:String->Void)
	{
		if (rawUrl == null || rawUrl.trim().length == 0)
		{
			showToast(txt('No download link available.', 'No hay enlace de descarga.'), OnlineUiKit.ACCENT_AMBER);
			return;
		}
		var url = rawUrl.trim();
		var modId = GameBananaClient.extractModIdFromUrl(url);
		var isDrive = GameBananaClient.isGoogleDriveUrl(url) || GameBananaClient.isGoogleDriveFolderUrl(url);
		var isExtMirror = !isDrive && modId <= 0 && GameBananaClient.isExternalBrowserMirrorUrl(url);
		if (modId > 0 || isDrive || isExtMirror)
		{
			openSubState(new ModDownloadFilesSubState(modId, title != null && title.length > 0 ? title : 'Mod', url, function(installedName:String)
			{
				OnlineCharPreviewUtil.invalidateSkinSourceCache();
				if (_destroyed || FlxG.state != this) return;
				refreshInstalledSongsCache(true);
				showToast(txt('Installed: ', 'Instalado: ') + installedName, OnlineUiKit.ACCENT_GREEN);
				if (onDone != null) onDone(installedName);
				else renderCurrentView();
			}));
		}
		else
		{
			OnlineUiKit.copyTextToClipboard(url);
			showToast(txt('Link copied to clipboard.', 'Enlace copiado al portapapeles.'), OnlineUiKit.ACCENT_BLUE);
		}
	}

	function openMissingModModal(sc:Dynamic, modUrl:String, differentPort:Bool = false)
	{
		clearModal();
		_modalOpen = true;
		var sName = Std.string(sc.song != null ? sc.song : 'Unknown');
		var pName = Std.string(sc.player != null ? sc.player : '');
		var scId = Std.string(sc.id != null ? sc.id : '');

		_modalGroup.add(OnlineUiKit.makeModalBackdrop(0xB8000000, 1.0, _camModal));
		var mw = 520;
		var mh = 286;
		var mx = FlxG.width * 0.5 - mw * 0.5;
		var my = FlxG.height * 0.5 - mh * 0.5;
		_modalGroup.add(MiuixUI.makeRoundedSprite(mx, my, mw, mh, OnlineUiKit.isDarkMode ? 0xF4151A28 : 0xFAFFFFFF, 20, 0x38FFFFFF, 1.0, _camModal));
		_modalGroup.add(makeTxt(mx + 28, my + 24, mw - 56,
			differentPort ? txt('Different Chart Port', 'Puerto de chart distinto') : txt('Chart Not Installed', 'Canción no instalada'),
			18, textPrimary(), true, LEFT, _camModal));
		_modalGroup.add(makeTxt(mx + 28, my + 56, mw - 56, sName + '  (' + Std.string(sc.difficulty) + ')', 13, 0xFF93C5FD, true, LEFT, _camModal));

		var details = txt('Player: ', 'Jugador: ') + pName
			+ '  ·  ' + txt('Score: ', 'Puntos: ') + formatNum(sc.score)
			+ '  ·  ' + txt('Acc: ', 'Prec.: ') + formatAcc(sc.accuracy != null ? Std.parseFloat(Std.string(sc.accuracy)) : 0)
			+ '\nFP: ' + formatNum(sc.points)
			+ (sc.misses != null ? ('  ·  Miss: ' + Std.string(sc.misses)) : '')
			+ (sc.verdict != null && Std.string(sc.verdict).length > 0 ? ('  ·  ' + Std.string(sc.verdict)) : '');
		_modalGroup.add(makeTxt(mx + 28, my + 86, mw - 56, details, 12, textSecondary(), false, LEFT, _camModal));

		var msg = differentPort
			? ((modUrl != null && modUrl.length > 0)
				? txt('You have a different port/chart of this song installed. Download the exact mod to watch this replay.', 'Tienes otro port/chart de esta canción instalado. Descarga el mod exacto para ver este replay.')
				: txt('You have a different port/chart installed, and no download link is registered for this chart.', 'Tienes otro port/chart instalado y no hay enlace registrado para este chart.'))
			: ((modUrl != null && modUrl.length > 0)
				? txt('Download the mod first to watch this replay, or submit a report below.', 'Descarga el mod para ver este replay o envía un reporte aquí abajo.')
				: txt('No download link is registered for this chart. You can still report the score.', 'Esta canción no tiene enlace registrado. Igual puedes reportar el puntaje.'));
		_modalGroup.add(makeTxt(mx + 28, my + 142, mw - 56, msg, 11, textMuted(), false, LEFT, _camModal));

		var by = my + mh - 58;
		if (modUrl != null && modUrl.length > 0)
		{
			_modalGroup.add(makeModalBtn(mx + 28, by, 180, 38, txt('Download Mod', 'Descargar Mod'), function()
			{
				closeModal();
				openModDownload(modUrl, sName);
			}, OnlineUiKit.ACCENT_BLUE, OnlineUiKit.ACCENT_BLUE_HOVER, BTN_WHITE));
		}
		_modalGroup.add(makeModalBtn(mx + (modUrl.length > 0 ? 220 : 28), by, 146, 38, txt('Report Score', 'Reportar'), function()
		{
			openReportModal(scId, sName + ' - ' + pName);
		}, 0x55EF4444, 0xAAEF4444, BTN_WHITE));
		_modalGroup.add(makeModalBtn(mx + mw - 126, by, 98, 38, txt('Close', 'Cerrar'), closeModal, surfaceInset(), surfaceHover(), textPrimary()));
	}

	function openReportModal(scoreId:String, targetLabel:String)
	{
		if (scoreId == null || scoreId.trim().length == 0) return;
		if (!OnlineManager.isLoggedIn())
		{
			showToast(txt('Sign in to report scores.', 'Inicia sesión para reportar.'), OnlineUiKit.ACCENT_AMBER);
			return;
		}
		clearModal();
		_modalOpen = true;
		_reportScoreId = scoreId.trim();
		_reportTargetLabel = targetLabel;

		_modalGroup.add(OnlineUiKit.makeModalBackdrop(0xB8000000, 1.0, _camModal));
		var mw = 520;
		var mh = 250;
		var mx = FlxG.width * 0.5 - mw * 0.5;
		var my = FlxG.height * 0.5 - mh * 0.5;
		_modalGroup.add(MiuixUI.makeRoundedSprite(mx, my, mw, mh, OnlineUiKit.isDarkMode ? 0xF4151A28 : 0xFAFFFFFF, 20, 0x38FFFFFF, 1.0, _camModal));
		_modalGroup.add(makeTxt(mx + 28, my + 22, mw - 56, txt('Report Score / Replay', 'Reportar Puntaje / Replay'), 18, textPrimary(), true, LEFT, _camModal));
		_modalGroup.add(makeTxt(mx + 28, my + 54, mw - 56, targetLabel, 12, 0xFFFCA5A5, true, LEFT, _camModal));
		_modalGroup.add(makeTxt(mx + 28, my + 84, mw - 56, txt('Write your reason (min 3 chars)', 'Escribe el motivo (mín. 3 letras)'), 11, textSecondary(), false, LEFT, _camModal));

		_reportReasonInput = new MiuixInputField(mx + 28, my + 108, mw - 56, 44, '', txt("e.g. He's using a FP farm chart and exploits...", 'ej. Usa un chart farm de FP y exploits...'), 12, _camModal);
		_reportReasonInput.maxLength = 300;
		_modalGroup.add(_reportReasonInput);

		var by = my + mh - 58;
		_modalGroup.add(makeModalBtn(mx + 28, by, 180, 38, txt('Submit Report', 'Enviar Reporte'), function()
		{
			var reason = (_reportReasonInput != null ? _reportReasonInput.text.trim() : '');
			if (reason.length < 3)
			{
				showToast(txt('Enter a short reason (min 3 chars).', 'Escribe un motivo (mín. 3 letras).'), OnlineUiKit.ACCENT_AMBER);
				return;
			}
			CompetitiveClient.submitReportAsync('score', _reportScoreId, reason, function(ok, err)
			{
				if (_destroyed) return;
				if (ok)
				{
					closeModal();
					showToast(txt('Report submitted for review.', 'Reporte enviado para revisión.'), OnlineUiKit.ACCENT_GREEN);
				}
				else
				{
					showToast(err != null ? err : txt('Failed to send report.', 'No se pudo enviar.'), OnlineUiKit.ACCENT_RED);
				}
			});
		}, OnlineUiKit.ACCENT_RED, OnlineUiKit.ACCENT_RED, BTN_WHITE));
		_modalGroup.add(makeModalBtn(mx + mw - 126, by, 98, 38, txt('Cancel', 'Cancelar'), closeModal, surfaceInset(), surfaceHover(), textPrimary()));
	}

	function clearModal()
	{
		PsychUIInputText.focusOn = null;
		_reportReasonInput = null;
		clearGroupDestroy(_modalGroup);
	}

	function closeModal()
	{
		clearModal();
		_modalOpen = false;
	}

	// ===================== UI HELPERS =====================

	function addCard(x:Float, y:Float, w:Int, h:Int, radius:Float, fill:Int, rim:Int):FlxSprite
	{
		var s = MiuixUI.makeRoundedSprite(x, y, w, h, fill, radius, rim, rim != 0 ? 1.0 : 0.0, _camUI);
		_contentGroup.add(s);
		return s;
	}

	// Allocation-free hover tile (tints a single cached rounded graphic via .color / .alpha)
	function addHoverTile(x:Float, y:Float, w:Int, h:Int, idleRgb:Int, idleAlpha:Float, hovRgb:Int, hovAlpha:Float, onClick:Void->Void):FlxSprite
	{
		var g = getSharedTintRectGfx();
		var s = new FlxSprite(x, y).loadGraphic(g);
		s.setGraphicSize(w, h);
		s.updateHitbox();
		s.antialiasing = true;
		s.active = false;
		s.scrollFactor.set();
		s.cameras = [_camUI];
		s.color = idleRgb & 0xFFFFFF;
		s.alpha = idleAlpha;
		_contentGroup.add(s);
		_hoverTargets.push({spr: s, idleRgb: idleRgb & 0xFFFFFF, idleAlpha: idleAlpha, hovRgb: hovRgb & 0xFFFFFF, hovAlpha: hovAlpha, isHov: false});
		_clickTargets.push({spr: s, onClick: onClick});
		return s;
	}

	function addHoverRow(x:Float, y:Float, w:Int, h:Int, idleCol:Int, hovRgb:Int, onClick:Void->Void):FlxSprite
	{
		var a = ((idleCol >>> 24) & 0xFF) / 255.0;
		var s = addHoverTile(x, y, w, h, idleCol & 0xFFFFFF, a, hovRgb & 0xFFFFFF, 0.92, onClick);
		return s;
	}

	static function getSharedTintRectGfx():FlxGraphic
	{
		if (_tintRectGfx != null && Paths.isGraphicValid(_tintRectGfx)) return _tintRectGfx;
		_tintRectGfx = MiuixUI.getCachedRoundedGraphic(64, 40, 0xFFEFEFEF, 10, 0, 0, false);
		return _tintRectGfx;
	}

	function makeHoverTextLink(x:Float, y:Float, w:Float, label:String, sz:Int, col:Int, onClick:Void->Void):FlxText
	{
		var t = makeTxt(x, y, w, label, sz, col, true, LEFT, _camUI);
		_contentGroup.add(t);
		var hitW = Std.int(Math.max(40, Math.min(w, label.length * sz * 0.65 + 16)));
		var hit = new FlxSprite(x, y).loadGraphic(getSharedTintRectGfx());
		hit.setGraphicSize(hitW, sz + 10);
		hit.updateHitbox();
		hit.alpha = 0.0;
		hit.scrollFactor.set();
		hit.cameras = [_camUI];
		_contentGroup.add(hit);
		_clickTargets.push({spr: hit, onClick: function()
		{
			FlxG.sound.play(Paths.sound('scrollMenu'), 0.5);
			onClick();
		}});
		return t;
	}

	function addIconBtn(x:Float, y:Float, w:Int, h:Int, icon:String, col:Int, onClick:Void->Void)
	{
		addHoverTile(x, y, w, h, 0xFFFFFF, 0.0, 0xFFFFFF, 0.14, function()
		{
			FlxG.sound.play(Paths.sound('scrollMenu'), 0.55);
			onClick();
		});
		var icoSz = 16;
		var spr = new FlxSprite(x + (w - icoSz) * 0.5, y + (h - icoSz) * 0.5).loadGraphic(makeVectorIcon(icon, icoSz, col));
		spr.antialiasing = true;
		spr.scrollFactor.set();
		spr.cameras = [_camUI];
		_contentGroup.add(spr);
	}

	function addBannedBadge(x:Float, y:Float)
	{
		var pill = MiuixUI.makeRoundedSprite(x, y, 56, 17, 0x38EF4444, 8, 0xAAEF4444, 1.0, _camUI);
		_contentGroup.add(pill);
		_contentGroup.add(makeTxt(x, y + 2, 56, 'BANNED', 8, 0xFFFCA5A5, true, CENTER, _camUI));
	}

	function addSquircleAvatar(cx:Float, cy:Float, size:Int, username:String, avatarHash:String, borderCol:Int)
	{
		var bmp:BitmapData = (avatarHash != null && avatarHash.length > 0)
			? OnlineAvatarManager.getBitmap(username, avatarHash, false)
			: null;
		if (bmp != null)
		{
			var tag = 'hub_' + username.toLowerCase() + '_' + avatarHash + '_' + size;
			_contentGroup.add(OnlineAvatarManager.makeSquirclePhotoSprite(cx, cy, size, bmp, tag, borderCol, surfaceCard(), _camUI));
		}
		else
		{
			_contentGroup.add(OnlineAvatarManager.makeMiuixInitialBgSprite(cx, cy, size, username, _camUI));
			var ini = OnlineAvatarManager.extractMiuixInitial(username);
			var fs = Std.int(Math.max(10, size * 0.40));
			_contentGroup.add(makeTxt(cx - size * 0.5, cy - fs * 0.65, size, ini, fs, BTN_WHITE, true, CENTER, _camUI));
		}
	}

	function makePillBtn(x:Float, y:Float, w:Int, h:Int, label:String, onClick:Void->Void, baseCol:Int, hovCol:Int, txtCol:Int, radius:Float, fontSize:Int):MiuixButton
	{
		return new MiuixButton(x, y, w, h, label, onClick, baseCol, hovCol, txtCol, radius, fontSize, _camUI);
	}

	function makeModalBtn(x:Float, y:Float, w:Int, h:Int, label:String, onClick:Void->Void, baseCol:Int, hovCol:Int, txtCol:Int):MiuixButton
	{
		return new MiuixButton(x, y, w, h, label, onClick, baseCol, hovCol, txtCol, 12, 12, _camModal);
	}

	// Crisp 2x HiDpi UI font matching OnlineMenuState and MiuixButton!
	function makeTxt(x:Float, y:Float, w:Float, str:String, sz:Int, col:Int, bold:Bool, align:FlxTextAlign, cam:FlxCamera):FlxText
	{
		return MiuixUI.makeText(x, y, w, str, sz, col, bold, align, cam);
	}

	inline function surfaceShell():Int return OnlineUiKit.isDarkMode ? 0xD2111622 : 0xEBFFFFFF;
	inline function surfaceCard():Int return OnlineUiKit.isDarkMode ? 0xCC171D2B : 0xF5F8FAFC;
	inline function surfaceRim():Int return OnlineUiKit.isDarkMode ? 0x22FFFFFF : 0x1A000000;
	inline function surfaceInset():Int return OnlineUiKit.isDarkMode ? 0xFF21293B : 0xFFE2E8F0;
	inline function surfaceHover():Int return OnlineUiKit.isDarkMode ? 0xFF2C364D : 0xFFCBD5E1;
	inline function textPrimary():Int return OnlineUiKit.isDarkMode ? 0xFFF1F5F9 : 0xFF0F172A;
	inline function textSecondary():Int return OnlineUiKit.isDarkMode ? 0xFFCBD5E1 : 0xFF334155;
	inline function textMuted():Int return OnlineUiKit.isDarkMode ? 0xFF8B99B0 : 0xFF64748B;
	inline function rowBg(idx:Int):Int
		return OnlineUiKit.isDarkMode ? (idx % 2 == 0 ? 0xCC1D2434 : 0x99171C29) : (idx % 2 == 0 ? 0xFFF1F5F9 : 0xFFE7ECF4);

	// ===================== VECTOR ICONS =====================

	public static function makeGlobeIconGraphic(sz:Int = 28):FlxGraphic
	{
		var key = '__uli_hub_globe_${sz}';
		var cached = FlxG.bitmap.get(key);
		if (cached != null && Paths.isGraphicValid(cached)) return cached;
		var sc = 3;
		var s = sz * sc;
		var bmp = new BitmapData(s, s, true, 0x00000000);
		var sh = new Shape();
		var g = sh.graphics;
		var cx = s * 0.5;
		var cy = s * 0.5;
		var r = s * 0.44;

		var mat = new Matrix();
		mat.createGradientBox(r * 2, r * 2, Math.PI * 0.28, cx - r, cy - r);
		g.beginGradientFill(GradientType.RADIAL, [0xFF60A5FA, 0xFF2563EB, 0xFF1E3A8A], [1.0, 1.0, 1.0], [0, 145, 255], mat);
		g.drawCircle(cx, cy, r);
		g.endFill();

		g.beginFill(0xFF4ADE80, 0.85);
		g.drawEllipse(cx - r * 0.52, cy - r * 0.42, r * 0.48, r * 0.36);
		g.drawEllipse(cx - r * 0.26, cy + r * 0.08, r * 0.30, r * 0.46);
		g.drawEllipse(cx + r * 0.14, cy - r * 0.30, r * 0.54, r * 0.32);
		g.drawEllipse(cx + r * 0.22, cy + r * 0.08, r * 0.34, r * 0.26);
		g.endFill();

		g.lineStyle(1.8 * sc * 0.65, 0xFFE0F2FE, 0.68);
		g.drawEllipse(cx - r * 0.44, cy - r, r * 0.88, r * 2);
		g.moveTo(cx - r, cy);
		g.lineTo(cx + r, cy);
		g.moveTo(cx - r * 0.86, cy - r * 0.46);
		g.lineTo(cx + r * 0.86, cy - r * 0.46);
		g.moveTo(cx - r * 0.86, cy + r * 0.46);
		g.lineTo(cx + r * 0.86, cy + r * 0.46);

		g.lineStyle(2.0 * sc * 0.7, 0xFFBAE6FD, 0.92);
		g.drawCircle(cx, cy, r);
		bmp.draw(sh, null, null, null, null, true);

		var spec = new Shape();
		spec.graphics.beginFill(0xFFFFFFFF, 0.30);
		spec.graphics.drawEllipse(cx - r * 0.55, cy - r * 0.68, r * 0.62, r * 0.28);
		spec.graphics.endFill();
		bmp.draw(spec, null, null, null, null, true);

		var out = new BitmapData(sz, sz, true, 0x00000000);
		var m = new Matrix();
		m.scale(1.0 / sc, 1.0 / sc);
		out.draw(bmp, m, null, null, null, true);
		bmp.dispose();
		return @:privateAccess OnlineUiKit.storeGraphic(key, out);
	}

	static function makeVectorIcon(kind:String, sz:Int = 16, col:Int = 0xFFFFFFFF):FlxGraphic
	{
		var key = '__uli_hub_ico_${kind}_${sz}_${StringTools.hex(col & 0xFFFFFF, 6)}';
		var cached = FlxG.bitmap.get(key);
		if (cached != null && Paths.isGraphicValid(cached)) return cached;
		var sc = 2;
		var s = sz * sc;
		var bmp = new BitmapData(s, s, true, 0x00000000);
		var sh = new Shape();
		var g = sh.graphics;
		var cx = s * 0.5;
		var cy = s * 0.5;
		var rgb = col & 0xFFFFFF;
		var lw = 2.0 * sc * 0.72;

		if (kind == 'eye')
		{
			g.lineStyle(lw, rgb, 0.95);
			g.moveTo(s * 0.12, cy);
			g.curveTo(cx, s * 0.16, s * 0.88, cy);
			g.curveTo(cx, s * 0.84, s * 0.12, cy);
			g.beginFill(rgb, 0.95);
			g.drawCircle(cx, cy, s * 0.14);
			g.endFill();
		}
		else if (kind == 'link')
		{
			g.lineStyle(lw, rgb, 0.95);
			g.drawRoundRect(s * 0.16, cy - s * 0.12, s * 0.42, s * 0.24, s * 0.24, s * 0.24);
			g.drawRoundRect(s * 0.42, cy - s * 0.12, s * 0.42, s * 0.24, s * 0.24, s * 0.24);
		}
		else if (kind == 'flag')
		{
			g.lineStyle(lw, rgb, 0.95);
			g.moveTo(s * 0.26, s * 0.16);
			g.lineTo(s * 0.26, s * 0.86);
			g.beginFill(rgb, 0.88);
			g.moveTo(s * 0.26, s * 0.18);
			g.lineTo(s * 0.80, s * 0.30);
			g.lineTo(s * 0.26, s * 0.52);
			g.lineTo(s * 0.26, s * 0.18);
			g.endFill();
		}
		else if (kind == 'play')
		{
			g.beginFill(rgb, 0.96);
			g.moveTo(s * 0.26, s * 0.18);
			g.lineTo(s * 0.82, cy);
			g.lineTo(s * 0.26, s * 0.82);
			g.lineTo(s * 0.26, s * 0.18);
			g.endFill();
		}
		else if (kind == 'refresh')
		{
			g.lineStyle(lw, rgb, 0.95);
			var rr = s * 0.30;
			var steps = 20;
			for (i in 0...steps)
			{
				var a = (-Math.PI * 0.2) + (i / (steps - 1)) * (Math.PI * 1.65);
				var px = cx + Math.cos(a) * rr;
				var py = cy + Math.sin(a) * rr;
				if (i == 0) g.moveTo(px, py) else g.lineTo(px, py);
			}
			g.beginFill(rgb, 0.95);
			g.moveTo(cx + rr * 0.72, cy - rr * 0.98);
			g.lineTo(cx + rr * 1.18, cy - rr * 0.32);
			g.lineTo(cx + rr * 0.44, cy - rr * 0.26);
			g.endFill();
		}

		bmp.draw(sh, null, null, null, null, true);
		var out = new BitmapData(sz, sz, true, 0x00000000);
		var m = new Matrix();
		m.scale(0.5, 0.5);
		out.draw(bmp, m, null, null, null, true);
		bmp.dispose();
		return @:privateAccess OnlineUiKit.storeGraphic(key, out);
	}

	// ===================== UTILS =====================

	static function normSongKey(raw:String):String
	{
		if (raw == null) return '';
		var s = Paths.formatToSongPath(raw);
		return s.replace('-', '').replace('_', '').trim().toLowerCase();
	}

	static function refreshInstalledSongsCache(force:Bool = false)
	{
		#if sys
		var now = haxe.Timer.stamp();
		if (!force && _installedKeys != null && (now - _installedScanAt) < 15.0) return;
		var map = new Map<String, Bool>();
		for (rt in ['assets/shared/data', 'assets/data', 'assets/songs'])
			scanSongDirKeys(rt, map);
		var modsRoot = Paths.mods();
		if (modsRoot != null && FileSystem.exists(modsRoot) && FileSystem.isDirectory(modsRoot))
		{
			try
			{
				for (m in FileSystem.readDirectory(modsRoot))
				{
					if (m == null || m.startsWith('.') || m.startsWith('_')) continue;
					var mp = modsRoot + '/' + m;
					if (!FileSystem.isDirectory(mp)) continue;
					scanSongDirKeys(mp + '/data', map);
					scanSongDirKeys(mp + '/data/songs', map);
					scanSongDirKeys(mp + '/songs', map);
				}
			}
			catch (_:Dynamic) {}
		}
		_installedKeys = map;
		_installedScanAt = now;
		#end
	}

	#if sys
	static function scanSongDirKeys(dir:String, out:Map<String, Bool>)
	{
		if (dir == null || !FileSystem.exists(dir) || !FileSystem.isDirectory(dir)) return;
		try
		{
			for (entry in FileSystem.readDirectory(dir))
			{
				if (entry == null || entry.startsWith('.')) continue;
				var full = dir + '/' + entry;
				if (!FileSystem.isDirectory(full)) continue;
				var k = normSongKey(entry);
				if (k.length > 0) out.set(k, true);
			}
		}
		catch (_:Dynamic) {}
	}
	#end

	static function isSongInstalledLocally(songName:String):Bool
	{
		#if sys
		if (songName == null || songName.trim().length == 0) return false;
		if (_installedKeys == null) refreshInstalledSongsCache(false);
		var k = normSongKey(songName);
		return _installedKeys != null && _installedKeys.exists(k);
		#else
		return false;
		#end
	}

	static function shorten(raw:String, maxLen:Int):String
	{
		if (raw == null) return '';
		var s = raw.trim();
		if (s.length <= maxLen) return s;
		return s.substr(0, Std.int(Math.max(1, maxLen - 2))) + '..';
	}

	static function formatNum(v:Dynamic):String
	{
		if (v == null) return '0';
		var n = Std.parseFloat(Std.string(v));
		if (Math.isNaN(n)) return '0';
		var i = Math.round(n);
		var neg = i < 0;
		var s = Std.string(neg ? -i : i);
		var out = '';
		var cnt = 0;
		var idx = s.length - 1;
		while (idx >= 0)
		{
			if (cnt > 0 && cnt % 3 == 0) out = ',' + out;
			out = s.charAt(idx) + out;
			cnt++;
			idx--;
		}
		return neg ? ('-' + out) : out;
	}

	static function formatAcc(acc:Float):String
	{
		if (Math.isNaN(acc)) return '0%';
		var pct = acc <= 1.01 ? (acc * 100.0) : acc;
		var r = Math.round(pct * 100.0) / 100.0;
		return '$r%';
	}

	static function formatDateShort(ms:Float):String
	{
		if (ms <= 0 || Math.isNaN(ms)) return '—';
		try
		{
			var d = Date.fromTime(ms);
			var dd = StringTools.lpad(Std.string(d.getDate()), '0', 2);
			var mm = StringTools.lpad(Std.string(d.getMonth() + 1), '0', 2);
			return '${d.getFullYear()}/$mm/$dd';
		}
		catch (_:Dynamic) { return '—'; }
	}

	static function formatLastSeen(agoSec:Int):String
	{
		if (agoSec < 60) return backend.Language.getPhrase('hub_last_now', 'Last online: just now');
		if (agoSec < 3600) return backend.Language.getPhrase('hub_last_m', 'Last online: {1}m ago', [Std.int(agoSec / 60)]);
		if (agoSec < 86400) return backend.Language.getPhrase('hub_last_h', 'Last online: {1}h ago', [Std.int(agoSec / 3600)]);
		return backend.Language.getPhrase('hub_last_d', 'Last online: {1}d ago', [Std.int(agoSec / 86400)]);
	}

	static function formatTimeAgo(ms:Float):String
	{
		if (ms <= 0 || Math.isNaN(ms)) return '';
		var sec = Std.int(Math.max(0, (Date.now().getTime() - ms) / 1000.0));
		if (sec < 60) return backend.Language.getPhrase('hub_ago_s', '{1}s ago', [sec]);
		if (sec < 3600) return backend.Language.getPhrase('hub_ago_m', '{1}m ago', [Std.int(sec / 60)]);
		if (sec < 86400) return backend.Language.getPhrase('hub_ago_h', '{1}h ago', [Std.int(sec / 3600)]);
		if (sec < 86400 * 30) return backend.Language.getPhrase('hub_ago_d', '{1}d ago', [Std.int(sec / 86400)]);
		return formatDateShort(ms);
	}

	function clearGroupDestroy(g:FlxGroup)
	{
		if (g == null || g.members == null) return;
		var copy = g.members.copy();
		g.clear();
		for (m in copy)
		{
			if (m != null) m.destroy();
		}
	}

	override public function update(elapsed:Float)
	{
		CompetitiveClient.pollMainCallbacks();
		OnlineAvatarManager.poll();
		OnlineManager.poll();
		GameBananaClient.pollMainCallbacks();

		if (_toastTimer > 0)
		{
			_toastTimer -= elapsed;
			if (_toastTimer <= 0)
			{
				_toastBg.visible = false;
				_toastTxt.visible = false;
			}
		}

		// Debounce avatar arrival so batch downloads rebuild UI once instead of thrashing RAM
		if (OnlineAvatarManager.version != _lastAvatarVer)
		{
			_lastAvatarVer = OnlineAvatarManager.version;
			_avatarDirty = true;
			_avatarDebounce = 0.25;
		}
		if (_avatarDirty)
		{
			_avatarDebounce -= elapsed;
			if (_avatarDebounce <= 0)
			{
				_avatarDirty = false;
				renderCurrentView();
			}
		}

		var typing = PsychUIInputText.focusOn != null;
		if (!typing && (FlxG.keys.justPressed.ESCAPE || FlxG.keys.justPressed.BACKSPACE))
		{
			FlxG.sound.play(Paths.sound('cancelMenu'), 0.6);
			goBack();
		}
		if (typing && _curView == VIEW_CHARTS && _chartsSearchInput != null && FlxG.keys.justPressed.ENTER)
		{
			_chartsSearch = _chartsSearchInput.text.trim();
			PsychUIInputText.focusOn = null;
			_chartsPage = 1;
			loadChartsData(true);
		}
		else if (typing && _curView == VIEW_HOME && _homeSearchInput != null && FlxG.keys.justPressed.ENTER)
		{
			_chartsSearch = _homeSearchInput.text.trim();
			PsychUIInputText.focusOn = null;
			_chartsPage = 1;
			switchView(VIEW_CHARTS, true);
		}

		// Zero-allocation hover tinting & clicks
		if (!_destroyed && !_modalOpen && subState == null && _camUI != null && _camUI.exists)
		{
			for (ht in _hoverTargets)
			{
				if (ht == null || ht.spr == null || !ht.spr.exists || !ht.spr.alive) continue;
				var hov = FlxG.mouse.overlaps(ht.spr, _camUI);
				if (hov != ht.isHov)
				{
					ht.isHov = hov;
					ht.spr.color = hov ? ht.hovRgb : ht.idleRgb;
					ht.spr.alpha = hov ? ht.hovAlpha : ht.idleAlpha;
				}
			}
			if (FlxG.mouse.justPressed)
			{
				for (i in 0..._clickTargets.length)
				{
					var ct = _clickTargets[_clickTargets.length - 1 - i];
					if (ct != null && ct.spr != null && ct.spr.exists && ct.spr.alive && FlxG.mouse.overlaps(ct.spr, _camUI))
					{
						ct.onClick();
						break;
					}
				}
			}
		}

		super.update(elapsed);
	}

	override public function destroy()
	{
		_destroyed = true;
		_clickTargets = [];
		_hoverTargets = [];
		PsychUIInputText.focusOn = null;
		OnlineManager.onFriendNotice = _prevOnFriendNotice;
		OnlineManager.onRoomJoined = _prevOnRoomJoined;
		OnlineManager.onErrorMessage = _prevOnErrorMessage;
		super.destroy();
		MiuixUI.clearCache();
		OnlineUiKit.clearCache();
		OnlineAvatarManager.clearRuntimeCaches();
		Paths.clearUnusedMemory();
		#if cpp
		try
		{
			#if android
			cpp.vm.Gc.run(true);
			cpp.vm.Gc.compact();
			#else
			cpp.vm.Gc.run(false);
			#end
		}
		catch (_:Dynamic) {}
		#end
	}
}
