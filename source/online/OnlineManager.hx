package online;

import haxe.Json;
import haxe.io.Bytes;
import online.OnlineModSync.ModManifestEntry;
#if sys
import sys.thread.Mutex;
#end

using StringTools;

typedef OnlinePlayer =
{
	var id:String;
	var name:String;
	@:optional var displayName:String;
	@:optional var isAccount:Null<Bool>;
	@:optional var avatarHash:String;
	@:optional var globalRank:Null<Int>;
	@:optional var globalFP:Null<Float>;
	@:optional var tags:Array<Dynamic>;
	@:optional var voiceDeafened:Null<Bool>;
	@:optional var mutedPeerIds:Array<String>;
	@:optional var showCustomSkins:Null<Bool>;
	@:optional var hiddenSkinIds:Array<String>;
	@:optional var pendingSkinIds:Array<String>;
	var platform:String;
	var isHost:Bool;
	var isSpectator:Bool;
	@:optional var noSync:Null<Bool>;
	var bfSide:Bool;
	var slotIndex:Int;
	var skin:String;
	@:optional var allowCharSwap:Null<Bool>;
	@:optional var muteSingSounds:Null<Bool>;
	var pickingSkin:Bool;
	var ping:Int;
	var modState:String;
	var modPercent:Int;
	var modMissingFiles:Int;
	var modMissingBytes:Int;
	var ready:Bool;
	@:optional var lobbyReady:Null<Bool>;
	@:optional var leftMatch:Null<Bool>;
	@:optional var ended:Null<Bool>;
	var score:Int;
	var misses:Int;
	var accuracy:Float;
	@:optional var lobbyOx:Null<Float>;
	@:optional var lobbyOy:Null<Float>;
}

typedef OnlineRoomSummary =
{
	var id:String;
	var name:String;
	var hostName:String;
	var song:String;
	var modFolder:String;
	var playerCount:Int;
	var totalCount:Int;
	var maxPlayers:Int;
	var inGame:Bool;
	var hasPassword:Bool;
	var streamOptimized:Bool;
	var syncMode:String;
	var winCondition:String;
	@:optional var hostAvatarHash:String;
	@:optional var allowCustomSkins:Null<Bool>;
	@:optional var version:String;
}

typedef OnlineRoomData =
{
	var id:String;
	var name:String;
	var hostId:String;
	var songSelectorId:String;
	var songProviderId:String;
	var isPrivate:Bool;
	var hasPassword:Bool;
	var maxPlayers:Int;
	var noFail:Bool;
	var allowSkins:Bool;
	@:optional var disableModcharts:Null<Bool>;
	@:optional var notesOnly:Null<Bool>;
	@:optional var turnCountdown:Null<Bool>;
	@:optional var fairPlayLock:Null<Bool>;
	@:optional var disableShaders:Null<Bool>;
	@:optional var shadersPolicy:String;
	@:optional var sideMode:String;
	@:optional var hasModchart:Null<Bool>;
	@:optional var modchartInfo:String;
	@:optional var hostDisableNoteRGB:Null<Bool>;
	@:optional var hostDisableNoteRGBPixel:Null<Bool>;
	@:optional var hostColorlessNotes:Null<Bool>;
	@:optional var hostDisableSplashRGB:Null<Bool>;
	@:optional var hostNoteColorScope:String;
	var winCondition:String;
	var syncMode:String;
	@:optional var transferMode:String;
	var streamOptimized:Bool;
	@:optional var streamOptExtreme:Null<Bool>;
	var inGame:Bool;
	var song:String;
	var songPath:String;
	var diff:String;
	var diffList:Array<String>;
	var modFolder:String;
	var modTitle:String;
	var weekName:String;
	var isBaseSong:Bool;
	@:optional var voiceTrack:String;
	@:optional var isCodename:Null<Bool>;
	@:optional var isVSlice:Null<Bool>;
	@:optional var portKeys:Null<Int>;
	@:optional var overchart:Null<Int>;
	var manifestCount:Int;
	var manifestTotalBytes:Int;
	@:optional var lobbyStageIdx:Null<Int>;
	var members:Array<OnlinePlayer>;
}

typedef OnlineChatEntry =
{
	var from:String;
	var name:String;
	@:optional var displayName:String;
	@:optional var isAccount:Null<Bool>;
	@:optional var color:String;
	var text:String;
	var system:Bool;
}

typedef OnlineResultRow =
{
	var id:String;
	var name:String;
	@:optional var displayName:String;
	@:optional var isAccount:Null<Bool>;
	var bfSide:Bool;
	var slotIndex:Int;
	var skin:String;
	var score:Int;
	var misses:Int;
	var accuracy:Float;
	var sicks:Int;
	var goods:Int;
	var bads:Int;
	var shits:Int;
	var maxCombo:Int;
	var ratingFC:String;
}

typedef OnlineMatchResultsData =
{
	var song:String;
	var diff:String;
	var modFolder:String;
	var winCondition:String;
	var winnerId:String;
	var bfTeamScore:Int;
	var dadTeamScore:Int;
	var results:Array<OnlineResultRow>;
}

typedef FullModPrompt =
{
	var modFolder:String;
	var modTitle:String;
	var mirrorUrl:String;
	var mirrorDlUrl:String;
	var trusted:Bool;
	var hostLabel:String;
	var rawHost:String;
}

typedef PendingModPrompt =
{
	var modFolder:String;
	var modTitle:String;
	var song:String;
	var missingIndices:Array<Int>;
	var missingBytes:Int;
	var totalManifestFiles:Int;
	var isTemporaryCache:Bool;
	var streamOptimized:Bool;
	@:optional var streamOptExtreme:Null<Bool>;
	var alteredCount:Int;
	var alteredSummary:String;
	var requireStrictCache:Bool;
	@:optional var mirrorUrl:String;
	@:optional var mirrorDlUrl:String;
	@:optional var chartHash:String;
}

typedef LivePlayerScore =
{
	var id:String;
	var name:String;
	var bfSide:Bool;
	var slotIndex:Int;
	var skin:String;
	@:optional var allowCharSwap:Null<Bool>;
	var score:Int;
	var misses:Int;
	var accuracy:Float;
	var fps:Int;
}

typedef OnlineAccountInfo =
{
	var username:String;
	var skin:String;
	@:optional var bio:String;
	@:optional var avatarHash:String;
	@:optional var avatarPendingHash:String;
	@:optional var avatarRejectReason:String;
	@:optional var hasEmail:Null<Bool>;
	@:optional var emailMasked:String;
	@:optional var voiceConsent:Null<Int>;
	@:optional var createdAt:Null<Float>;
	var wins:Int;
	var matches:Int;
	var friendsCount:Int;
	var incomingCount:Int;
}

typedef OnlineFriendEntry =
{
	var username:String;
	var status:String; // 'lobby' | 'online' | 'ingame' | 'offline'
	var roomId:String;
	var roomName:String;
	var hasPassword:Bool;
	var song:String;
	var skin:String;
	@:optional var bio:String;
	@:optional var avatarHash:String;
	var wins:Int;
	var matches:Int;
	@:optional var lastSeenAt:Null<Float>;
	@:optional var lastSeenAgoSec:Null<Int>;
}

typedef OnlineUserProfile =
{
	var username:String;
	var skin:String;
	@:optional var bio:String;
	@:optional var avatarHash:String;
	@:optional var avatarPendingHash:String;
	@:optional var avatarRejectReason:String;
	@:optional var hasEmail:Null<Bool>;
	@:optional var emailMasked:String;
	@:optional var voiceConsent:Null<Int>;
	@:optional var createdAt:Null<Float>;
	var wins:Int;
	var matches:Int;
	@:optional var status:String;
	@:optional var roomId:String;
	@:optional var roomName:String;
	@:optional var hasPassword:Null<Bool>;
	@:optional var song:String;
	@:optional var isFriend:Null<Bool>;
	@:optional var hasPendingIn:Null<Bool>;
	@:optional var hasPendingOut:Null<Bool>;
	@:optional var globalRank:Null<Int>;
	@:optional var globalFP:Null<Float>;
	@:optional var avgAccuracy:Null<Float>;
	@:optional var role:String;
	@:optional var tags:Array<Dynamic>;
	@:optional var banned:Null<Bool>;
	@:optional var lastSeenAt:Null<Float>;
	@:optional var lastSeenAgoSec:Null<Int>;
}

typedef OnlineFriendRequest =
{
	var username:String;
	var at:Float;
}

typedef OnlineRoomInvite =
{
	var from:String;
	var roomId:String;
	var roomName:String;
	var password:String;
	var song:String;
	var diff:String;
}

typedef OnlineSuggestionItem =
{
	var id:String;
	var title:String;
	var question:String;
	var createdAt:Float;
}

class OnlineManager
{
	public static inline final PROTOCOL_VERSION:Int = 1;
	public static inline final DEFAULT_SERVER_URL:String = 'wss://ulisegas-online-singapore.onrender.com';
	public static inline final SECONDARY_SERVER_URL:String = '';
	static inline final SERVERS_LIST_HOST:String = 'raw.githubusercontent.com';
	static inline final SERVERS_LIST_PATH:String = '/xUsoCarrusoX3/Uli-engine/main/online_server/servers.txt';
	static var _resolvedCloudUrl:String = '';
	static var _cloudServerChain:Array<String> = [DEFAULT_SERVER_URL];
	static var _activeServerIdx:Int = 0;
	static var _failoverHopsThisAttempt:Int = 0;
	static var _serverListProbeStarted:Bool = false;
	static var _serverListProbeOk:Bool = false;
	static var _serverListProbeAt:Float = 0.0;
	public static var pendingSuggestions:Array<OnlineSuggestionItem> = [];
	static var _dismissedSessionSuggestions:Map<String, Bool> = new Map();
	static var _suggestionFetchStarted:Bool = false;
	static var _suggestionReplyCb:Bool->String->Void = null;
	#if sys
	static var _suggMutex:sys.thread.Mutex = new sys.thread.Mutex();
	static var _suggReadyQueue:Array<OnlineSuggestionItem> = [];
	#end
	static var _lastPollStateRef:flixel.FlxState = null;
	static var _lastPollStateIsOnline:Bool = false;

	public static var ws(default, null):NativeWebSocket = null;
	public static var connected(default, null):Bool = false;
	public static var connecting(default, null):Bool = false;
	public static var myId(default, null):String = '';
	public static var pingMs(default, null):Int = 0;
	public static var edgePingMs(default, null):Int = 0;
	public static var serverPingSource(default, null):String = 'control';
	public static var serverTransferPolicy(default, null):String = 'p2p_first';
	public static var wtEndpoint(default, null):String = '';
	public static var wtTicket(default, null):String = '';
	public static var wtCertSha256(default, null):String = '';
	static var _guestDeferredP2PTid:String = '';
	static var _deferredPeerSkinP2PTids:Map<String, Bool> = new Map();
	static var _skinFallbackToP2P:Map<String, {fn:Void->Void, at:Float}> = new Map();

	public static inline function getEffectivePingMs():Int
	{
		return (serverPingSource == 'edge' && edgePingMs > 0) ? edgePingMs : pingMs;
	}

	static function resetServerNetPolicy():Void
	{
		serverPingSource = 'control';
		serverTransferPolicy = 'p2p_first';
		wtEndpoint = '';
		wtTicket = '';
		wtCertSha256 = '';
		edgePingMs = 0;
		_guestDeferredP2PTid = '';
		_deferredPeerSkinP2PTids.clear();
		_skinFallbackToP2P.clear();
		OnlineCloudDrop.clearServerPolicy();
		OnlineServerInfo.liveModSources = null;
		OnlineWtClient.disconnect();
	}

	static function applyServerNetPolicy(msg:Dynamic):Void
	{
		if (msg == null) return;
		var dropTok:String = (msg.dropUploadToken != null) ? Std.string(msg.dropUploadToken).trim() : '';
		if (msg.modSources != null && Std.isOfType(msg.modSources, Array))
		{
			OnlineServerInfo.liveModSources = OnlineServerInfo.parseModSources(msg.modSources);
			if (OnlineServerInfo.onUpdated != null) OnlineServerInfo.onUpdated();
		}
		if (msg.netPolicy != null)
		{
			var np = OnlineServerInfo.parseNetPolicy(msg.netPolicy);
			if (np != null)
			{
				serverPingSource = np.pingSource;
				serverTransferPolicy = np.transferPolicy;
				OnlineCloudDrop.applyServerPolicy(
					np.dropRelayUrl,
					np.allowedDropHosts,
					np.transferPolicy == 'edge_only',
					dropTok.length > 0 ? dropTok : OnlineCloudDrop.dynamicDropToken,
					np.dropMode,
					np.dropPartMb,
					np.dropUploadConcurrency,
					np.dropStreamChunkKb,
					np.dropTimeoutSec,
					np.dropProgressMs,
					np.dropFallbackToStore,
					np.dropCompress,
					np.dropCacheReuse,
					np.dropCacheTtlSec,
					np.dropDlWorkers,
					np.dropDlRetries,
					np.guestRetryLimit,
					np.guestRetryDelayMs,
					np.preferTempCache,
					np.cacheMaxMb,
					np.dropCoalesce,
					np.dropFullBundleRatio,
					np.dropSupersetMaxRatio
				);
			}
		}
		else if (dropTok.length > 0)
		{
			OnlineCloudDrop.dynamicDropToken = dropTok;
		}
		if (msg.wtEndpoint != null) wtEndpoint = Std.string(msg.wtEndpoint).trim();
		if (msg.wtTicket != null) wtTicket = Std.string(msg.wtTicket).trim();
		if (msg.wtCertSha256 != null) wtCertSha256 = Std.string(msg.wtCertSha256).trim().toLowerCase();
		OnlineWtClient.onStateChanged = function(isReady:Bool)
		{
			if (!isReady) edgePingMs = 0;
			if (connected) sendJson({t: 'wtReady', ready: isReady});
		};
		OnlineWtClient.onJsonDatagram = handleWtGameplayDatagram;
		if (wtEndpoint.length > 0 && OnlineWtClient.isSupported())
		{
			var _wtT0:Float = haxe.Timer.stamp();
			OnlineWtClient.connect(wtEndpoint, wtTicket, wtCertSha256);
			var _wtDt:Int = Math.round((haxe.Timer.stamp() - _wtT0) * 1000);
			if (_wtDt >= 10) logFreeze('ONL:WT_CONN', 'dt=' + _wtDt + 'ms ep=' + wtEndpoint);
		}
	}

	static var _wtRecentEvents:Array<{k:String, at:Float}> = [];

	static function isDuplicateGameplayEvent(msg:Dynamic):Bool
	{
		if (msg == null || msg.t == null || msg.from == null) return false;
		var key = Std.string(msg.t) + '|' + Std.string(msg.from) + '|' + Std.string(msg.time) + '|' + Std.string(msg.data) + '|' + (msg.sus == true ? '1' : '0');
		var now = haxe.Timer.stamp();
		while (_wtRecentEvents.length > 0 && (now - _wtRecentEvents[0].at) > 2.0)
			_wtRecentEvents.shift();
		for (ev in _wtRecentEvents)
			if (ev.k == key) return true;
		_wtRecentEvents.push({k: key, at: now});
		if (_wtRecentEvents.length > 32) _wtRecentEvents.shift();
		return false;
	}

	static function sendGameplayDatagram(payload:Dynamic):Void
	{
		if (isLanMode || !OnlineWtClient.connected || wtEndpoint.length == 0 || myId.length == 0 || payload == null)
			return;
		payload.from = myId;
		OnlineWtClient.sendJsonDatagram(payload);
	}

	static function handleWtGameplayDatagram(msg:Dynamic):Void
	{
		if (!connected || isLanMode || room == null || room.members == null || msg == null || msg.t == null || msg.from == null)
			return;
		var t = Std.string(msg.t);
		if (t != 'noteHit' && t != 'noteMiss' && t != 'strumPlay' && t != 'charPlay')
			return;
		var fromId = Std.string(msg.from).trim();
		if (fromId.length == 0 || fromId == myId)
			return;
		var member:OnlinePlayer = null;
		for (m in room.members)
		{
			if (m != null && m.id == fromId)
			{
				member = m;
				break;
			}
		}
		if (member == null || member.isSpectator)
			return;
		if (t == 'charPlay' && msg.anim != null && Std.string(msg.anim).startsWith('__mech_'))
			return;
		msg.from = fromId;
		msg.bfSide = member.bfSide;
		msg.slotIndex = member.slotIndex;
		handleDecodedMessage(msg);
	}
	public static var serverOnlineCount(default, null):Int = 0;
	public static var serverRoomCount(default, null):Int = 0;

	public static var room(default, null):OnlineRoomData = null;
	public static var publicRooms(default, null):Array<OnlineRoomSummary> = [];
	public static var chatLog(default, null):Array<OnlineChatEntry> = [];
	public static var currentManifest(default, null):Array<ModManifestEntry> = [];
	static var _serverMaxManifestBytes:Float = 256.0 * 1024.0 * 1024.0;
	static var _serverMaxSingleFileBytes:Int = 64 * 1024 * 1024;
	public static var pendingModPrompt(default, null):PendingModPrompt = null;
	public static var fullModPrompt(default, null):FullModPrompt = null;
	static var _dismissedFullModKeys:Map<String, Bool> = new Map();
	public static var lastResults(default, null):OnlineMatchResultsData = null;
	public static var lastMatchBfChar:String = '';
	public static var lastMatchDadChar:String = '';
	public static var lastMatchBfIcon:String = '';
	public static var lastMatchDadIcon:String = '';
	public static var lastMatchBfIconPath:String = '';
	public static var lastMatchDadIconPath:String = '';
	public static var lastMatchSongBfChar:String = '';
	public static var lastMatchSongDadChar:String = '';
	public static var lastMatchSongBfIcon:String = '';
	public static var lastMatchSongDadIcon:String = '';
	public static var lastError(default, null):String = '';
	public static var pendingDetailedError:{title:String, details:String} = null;
	public static var statusText(default, null):String = 'Disconnected';

	public static var inMatch(default, null):Bool = false;
	public static var isLanMode(default, null):Bool = false;
	public static var isHostingLanServer(default, null):Bool = false;
	public static var lanServerPort(default, null):Int = LanDiscovery.DEFAULT_LAN_PORT;
	public static var lanHostDisplayIp(default, null):String = '';
	public static var lanConnectedAddress(default, null):String = '';
	static var _connectEpoch:Int = 0;
	static var _clientInstanceId:String = '';
	static var _pendingRoomJoinedNotify:Bool = false;
	static var _pollHooked:Bool = false;
	static var _pollFrameSeq:Int = 0;
	static var _lastPolledSeq:Int = -1;

	static function getClientInstanceId():String
	{
		if (_clientInstanceId.length == 0)
		{
			var seed = '${Date.now().getTime()}:${Math.random()}:${Std.random(0x7fffffff)}';
			_clientInstanceId = haxe.crypto.Sha256.encode(seed).substr(0, 16);
		}
		return _clientInstanceId;
	}

	public static inline function canCustomizeTransfer():Bool
	{
		// v2.7-2: mod assets stream via P2P / zero-Render cloud drop
		return true;
	}

	public static function getLanShareAddress():String
	{
		if (isHostingLanServer)
		{
			var ip = (lanHostDisplayIp != null && lanHostDisplayIp.length > 0 && lanHostDisplayIp != '127.0.0.1')
				? lanHostDisplayIp
				: LanDiscovery.getPrimaryLocalIp(false);
			lanHostDisplayIp = ip;
			return (lanServerPort == LanDiscovery.DEFAULT_LAN_PORT) ? ip : '$ip:$lanServerPort';
		}
		if (lanConnectedAddress != null && lanConnectedAddress.length > 0)
			return lanConnectedAddress;
		return LanDiscovery.getPrimaryLocalIp(false);
	}

	public static function setLanMode(enabled:Bool)
	{
		if (isLanMode == enabled) return;
		disconnectQuietly();
		isLanMode = enabled;
		publicRooms = [];
		lastError = '';
		statusText = enabled ? 'Local Wi-Fi Ready' : 'Disconnected';
		if (onConnectedChanged != null) onConnectedChanged(false);
	}

	public static function stopLanServer()
	{
		if (isHostingLanServer || LanLocalServer.isRunning)
		{
			LanLocalServer.stop();
		}
		isHostingLanServer = false;
		lanServerPort = LanDiscovery.DEFAULT_LAN_PORT;
		lanHostDisplayIp = '';
	}

	static var _lastJoinRequest:{lan:Bool, target:String, roomId:String, title:String} = null;

	public static function setJoinPromptTitle(title:String)
	{
		if (_lastJoinRequest != null && title != null && title.trim().length > 0)
			_lastJoinRequest.title = title.trim();
	}

	public static function getLastJoinTitle():String
	{
		if (_lastJoinRequest == null) return '';
		if (_lastJoinRequest.title != null && _lastJoinRequest.title.length > 0) return _lastJoinRequest.title;
		return _lastJoinRequest.roomId != null && _lastJoinRequest.roomId.length > 0 ? _lastJoinRequest.roomId : _lastJoinRequest.target;
	}

	public static function retryLastJoinWithPassword(password:String)
	{
		if (_lastJoinRequest == null) return;
		var req = _lastJoinRequest;
		if (req.lan)
			connectLanAndJoin(req.target, req.roomId, password != null ? password : '');
		else
			joinRoom(req.roomId, password != null ? password : '');
	}

	public static function connectLanAndJoin(rawAddress:String, roomCode:String = '', password:String = '')
	{
		var parsed = LanDiscovery.parseLanAddress(rawAddress);
		if (parsed.host.length == 0)
		{
			if (onErrorMessage != null) onErrorMessage('Enter a valid host IP address.');
			return;
		}

		// keep LanDiscovery running while attempting TCP connect (UDP 2568 does not conflict with TCP 2567)
		// so if the join times out or fails, the room list remains live
		stopLanServer();
		isLanMode = true;
		pendingDetailedError = null;
		pendingServerUpdateVersion = '';
		lanConnectedAddress = (parsed.port == LanDiscovery.DEFAULT_LAN_PORT) ? parsed.host : '${parsed.host}:${parsed.port}';

		backend.ClientPrefs.data.onlineLastLanIp = lanConnectedAddress;
		backend.ClientPrefs.saveSettings();

		var targetUrl = 'ws://${parsed.host}:${parsed.port}';
		var codeClean = (roomCode != null && roomCode.trim().length > 0) ? roomCode.trim().toUpperCase() : 'AUTO';
		_lastJoinRequest = {lan: true, target: rawAddress, roomId: codeClean, title: lanConnectedAddress};
		connect(targetUrl, function()
		{
			chatLog = [];
			pendingModPrompt = null;
			sendJson({t: 'joinRoom', roomId: codeClean, password: password != null ? password : ''});
		});
	}

	public static function hostLanAndCreateRoom(
		roomName:String,
		isPrivate:Bool = false,
		password:String = '',
		noFail:Bool = true,
		syncMode:String = 'song',
		streamOptimized:Bool = true,
		maxPlayers:Int = 8,
		allowSkins:Bool = true,
		winCondition:String = 'score',
		disableModcharts:Bool = false,
		disableShaders:Bool = false,
		shadersPolicy:String = 'on',
		streamOptExtreme:Bool = false,
		fairPlayLock:Bool = false
	)
	{
		localStreamOptExtreme = streamOptimized && streamOptExtreme;
		var effShadersPolicy:String = normalizeShadersPolicy(shadersPolicy, disableShaders);
		#if sys
		LanDiscovery.stopScanning(true);
		#end
		disconnectQuietly();
		isLanMode = true;
		pendingDetailedError = null;
		pendingServerUpdateVersion = '';

		if (!LanLocalServer.start(LanDiscovery.DEFAULT_LAN_PORT))
		{
			var err = LanLocalServer.lastError.length > 0 ? LanLocalServer.lastError : 'Failed to start local LAN server.';
			lastError = err;
			statusText = 'LAN Error';
			if (onErrorMessage != null) onErrorMessage(err);
			return;
		}

		isHostingLanServer = true;
		lanServerPort = LanLocalServer.boundPort;
		lanHostDisplayIp = LanDiscovery.getPrimaryLocalIp(#if android true #else false #end);
		lanConnectedAddress = (lanServerPort == LanDiscovery.DEFAULT_LAN_PORT) ? lanHostDisplayIp : '$lanHostDisplayIp:$lanServerPort';
		#if (sys && !android)
		sys.thread.Thread.create(function()
		{
			var freshIp = LanDiscovery.getPrimaryLocalIp(true);
			if (freshIp != null && freshIp.length > 0 && freshIp != lanHostDisplayIp)
			{
				runOnMain(function()
				{
					lanHostDisplayIp = freshIp;
					lanConnectedAddress = (lanServerPort == LanDiscovery.DEFAULT_LAN_PORT) ? lanHostDisplayIp : '$lanHostDisplayIp:$lanServerPort';
				});
			}
		});
		#end

		var localUrl = 'ws://127.0.0.1:$lanServerPort';
		connect(localUrl, function()
		{
			chatLog = [];
			pendingModPrompt = null;
			matchStrictCache = false;
			sendJson({
				t: 'createRoom',
				roomName: roomName,
				isPrivate: isPrivate,
				password: password,
				noFail: noFail,
				syncMode: 'song',
				transferMode: 'link',
				streamOptimized: streamOptimized,
				streamOptExtreme: streamOptimized && streamOptExtreme,
				maxPlayers: maxPlayers,
				allowSkins: allowSkins,
				disableModcharts: disableModcharts,
				notesOnly: backend.ClientPrefs.data.notesOnly,
				turnCountdown: backend.ClientPrefs.data.turnCountdown,
				fairPlayLock: fairPlayLock,
				disableShaders: effShadersPolicy == 'off',
				shadersPolicy: effShadersPolicy,
				hostDisableNoteRGB: backend.ClientPrefs.data.disableNoteRGB,
				hostDisableNoteRGBPixel: backend.ClientPrefs.data.disableNoteRGBPixel,
				hostColorlessNotes: backend.ClientPrefs.data.colorlessNotes,
				hostDisableSplashRGB: backend.ClientPrefs.data.disableSplashRGB,
				hostNoteColorScope: backend.ClientPrefs.data.noteColorScope,
				winCondition: winCondition
			});
		});
	}
	public static var localStreamOptExtreme:Bool = false;

	public static inline function isStreamOptExtreme():Bool
	{
		if (room != null && room.streamOptimized != true) return false;
		if (room != null && room.streamOptExtreme != null) return room.streamOptExtreme == true;
		return isSongProvider() && localStreamOptExtreme;
	}

	public static var matchNoFail(default, null):Bool = true;
	public static var matchAllowSkins(default, null):Bool = true;
	public static var matchDisableModcharts(default, null):Bool = false;
	public static var matchNotesOnly(default, null):Bool = false;
	public static var matchTurnCountdown(default, null):Bool = true;
	public static var matchFairPlayLock(default, null):Bool = false;
	public static var matchDisableShaders(default, null):Bool = false;
	public static var matchShadersPolicy(default, null):String = 'on';
	static var _savedShadersPref:Null<Bool> = null;
	public static var matchHostDisableNoteRGB(default, null):Bool = false;
	public static var matchHostDisableNoteRGBPixel(default, null):Bool = false;
	public static var matchHostColorlessNotes(default, null):Bool = false;
	public static var matchHostDisableSplashRGB(default, null):Bool = false;
	public static var matchHostNoteColorScope(default, null):String = 'All';
	public static var matchWinCondition(default, null):String = 'score';
	public static var matchStrictCache(default, null):Bool = false;
	public static var isSelectingSong:Bool = false;
	public static var liveScores(default, null):Map<String, LivePlayerScore> = new Map();

	// backwards-friendly single-opponent accessors
	public static var remoteScore(default, null):Int = 0;
	public static var remoteMisses(default, null):Int = 0;
	public static var remoteAccuracy(default, null):Float = 100.0;
	public static var remoteName(default, null):String = 'Opponent';

	// UI callbacks
	public static var onConnectedChanged:Bool->Void = null;
	public static var onServerStatsUpdated:Void->Void = null;
	public static var onRoomListUpdated:Array<OnlineRoomSummary>->Void = null;
	public static var onRoomJoined:Void->Void = null;
	public static var onRoomUpdated:Void->Void = null;
	public static var onLeftRoom:String->Void = null;
	public static var onServerUpdate:String->Bool->Void = null;
	public static var pendingServerUpdateVersion:String = '';
	public static var onChatAdded:OnlineChatEntry->Void = null;
	public static var onErrorMessage:String->Void = null;
	public static var onRoomPasswordRequired:String->Void = null;
	public static var onDetailedError:String->String->Void = null;
	public static var onModPromptChanged:Void->Void = null;
	public static var onFullModPromptChanged:Void->Void = null;
	public static var onLobbyPose:String->Int->Bool->Bool->Void = null;
	public static var onLobbyEmote:String->String->Void = null;
	public static var onMatchEmote:String->String->Void = null;
	public static var onLobbyMove:String->Float->Float->Void = null;
	public static var onSongPreviewReady:Void->Void = null;
	static var _lastRoomSongIdentity:String = '';
	static var _lastSyncedSkinsKey:String = '';
	static var _skinResyncScheduledEpoch:Int = 0;

	// account & friends state + callbacks
	public static var account(default, null):OnlineAccountInfo = null;
	public static var friends(default, null):Array<OnlineFriendEntry> = [];
	public static var friendsUpdatedAt:Float = 0;
	public static var incomingRequests(default, null):Array<OnlineFriendRequest> = [];
	public static var outgoingRequests(default, null):Array<OnlineFriendRequest> = [];
	public static var pendingInvite(default, null):OnlineRoomInvite = null;
	public static var invitesSilencedUntilMs(default, null):Float = 0;
	public static var quietMode:Bool = false;
	public static var lastBanNotice:String = '';
	static var _autoRetryAfterSec:Float = 0.0;
	static var _autoRetryStep:Int = 0;
	static var _autoBlocked:Bool = false;
	public static var onAccountUpdated:Void->Void = null;
	public static var onAvatarResult:Bool->String->String->Void = null;
	public static var onPasswordChanged:Void->Void = null;
	public static var onEmailResult:Bool->String->Void = null;
	public static var onResetResult:Bool->String->String->Void = null;
	public static var onAuthError:String->Void = null;
	public static var onFriendsUpdated:Void->Void = null;
	public static var onFriendNotice:Bool->String->Void = null;
	public static var onRoomInviteReceived:OnlineRoomInvite->Void = null;
	public static var onUserProfileLoaded:Bool->OnlineUserProfile->String->Void = null;
	public static var onReportResult:Bool->String->String->Void = null;

	// PlayState gameplay callbacks
	public static var onEnterPlayState:Dynamic->Void = null;
	public static var onReadyProgress:Int->Int->Void = null;
	public static var onStartSong:Dynamic->Void = null;
	public static var onRemoteNoteHit:Dynamic->Void = null;
	public static var onRemoteNoteMiss:Dynamic->Void = null;
	public static var onRemoteStrumPlay:Dynamic->Void = null;
	public static var onRemoteCharPlay:Dynamic->Void = null;
	public static var onClockSync:Dynamic->Void = null;
	public static var onRemoteMechKey:Dynamic->Void = null;
	public static var onRemoteMechAction:Dynamic->Void = null;
	public static var onRemoteFpsUpdate:Void->Void = null;
	public static var matchPortKeys:Int = 0;
	public static var matchOverchart:Int = 0;
	public static var onMatchResults:OnlineMatchResultsData->Void = null;
	public static var onReturnLobby:String->Void = null;
	public static var onInGameChatAdded:OnlineChatEntry->Void = null;

	static var _lastSentFps:Int = 0;

	static var _bufferedStartSong:Dynamic = null;

	static var _pingTimer:Float = 0;
	static var _pingSentAt:Float = 0;
	static var _lastPollTime:Float = 0;
	static var _clockSamples:Array<{rtt:Float, offset:Float, at:Float}> = [];
	static var _serverClockOffsetMs:Float = 0.0;
	static var _hasServerClockSync:Bool = false;
	static var _burstPingsRemaining:Int = 0;
	static var _burstPingTimer:Float = 0.0;
	static var _pendingConnectAction:Void->Void = null;
	static var _lastRequestedIndices:Array<Int> = [];
	static var _lastRequestedBytes:Int = 0;
	static var _lastRequestedIsTemp:Bool = true;
	static var _lastRequestedIsOpt:Bool = false;
	static var _lastCancelledPrompt:PendingModPrompt = null;
	#if sys
	static var _hostDropMeta:Map<String, {modF:String, manifest:Array<OnlineModSync.ModManifestEntry>, files:Array<Int>, streamOpt:Bool, streamExt:Bool, silent:Bool, retries:Int, excluded:Array<String>}> = new Map();
	static var _hostDropUrlCache:Map<String, Array<{srcTid:String, urls:Array<String>, totalParts:Int, totalBytes:Float, createdAt:Float, fileSet:Map<String, Bool>, fileCount:Int}>> = new Map();
	static var _hostDropCachedKeyByTid:Map<String, {bucket:String, srcTid:String}> = new Map();
	static var _dropUsedSrcTid:Map<String, Bool> = new Map();
	static var _hostDropInFlightMutex:Mutex = new Mutex();
	static var _hostDropInFlight:Map<String, Array<{leaderTid:String, totalBytes:Float, fileSet:Map<String, Bool>, fileCount:Int, waiters:Array<{tid:String, silent:Bool}>, emittedUrls:Array<{idx:Int, url:String, totalParts:Int}>}>> = new Map();
	#end

	#if sys
	static var _mainQueueMutex:Mutex = new Mutex();
	#end
	static var _mainQueue:Array<{fn:Void->Void, pos:haxe.PosInfos}> = [];

	public static function isLoggedIn():Bool
	{
		return !isLanMode && account != null && account.username != null && account.username.length > 0;
	}

	public static function isDefaultGuestNickname(raw:String):Bool
	{
		var clean:String = stripNamePrefix(raw);
		if (clean.length < 2) return true;
		return ~/^player[0-9]*$/i.match(clean);
	}

	public static function needsCustomNickname():Bool
	{
		if (isLoggedIn()) return false;
		if (!isLanMode && backend.ClientPrefs.data != null)
		{
			var tok:String = getSavedAuthToken();
			if (tok != null && tok.length > 0) return false;
		}
		var raw:String = (backend.ClientPrefs.data != null) ? backend.ClientPrefs.data.onlineNickname : '';
		return isDefaultGuestNickname(raw);
	}

	public static function getNickname():String
	{
		if (account != null && account.username != null && account.username.trim().length > 0)
			return account.username.trim();
		var nm = backend.ClientPrefs.data.onlineNickname;
		if (nm != null)
		{
			var stripped = stripNamePrefix(nm);
			if (stripped != nm) nm = stripped;
		}
		if (nm == null || nm.trim().length == 0)
		{
			nm = 'Player' + Std.string(1000 + Std.random(9000));
			backend.ClientPrefs.data.onlineNickname = nm;
			backend.ClientPrefs.saveSettings();
		}
		return nm.trim();
	}

	public static function stripNamePrefix(raw:String):String
	{
		if (raw == null) return '';
		var s = raw.trim();
		while (s.length > 0 && (s.startsWith('@') || s.startsWith('~')))
			s = s.substr(1).trim();
		return s;
	}

	public static function findRoomMember(memberId:String):OnlinePlayer
	{
		if (memberId == null || memberId.length == 0 || room == null || room.members == null)
			return null;
		for (m in room.members)
		{
			if (m != null && m.id == memberId)
				return m;
		}
		return null;
	}

	public static function formatMemberDisplay(member:OnlinePlayer):String
	{
		if (member == null) return '~Player';
		if (member.displayName != null && member.displayName.trim().length > 0)
			return member.displayName.trim();
		var isAcc:Bool = (member.isAccount != null) ? (member.isAccount == true) : (member.id == myId && isLoggedIn());
		var base:String = stripNamePrefix(member.name);
		if (base.length == 0) base = 'Player';
		return (isAcc ? '@' : '~') + base;
	}

	public static function resolveDisplayName(?memberId:String = '', ?rawName:String = '', ?isAccountFlag:Null<Bool> = null, ?explicitDisplay:String = ''):String
	{
		if (explicitDisplay != null && explicitDisplay.trim().length > 0)
			return explicitDisplay.trim();
		var m:OnlinePlayer = findRoomMember(memberId);
		if (m != null)
			return formatMemberDisplay(m);
		var isAcc:Bool = (isAccountFlag != null) ? (isAccountFlag == true) : (memberId != null && memberId.length > 0 && memberId == myId && isLoggedIn());
		var base:String = stripNamePrefix(rawName);
		if (base.length == 0) base = 'Player';
		return (isAcc ? '@' : '~') + base;
	}

	public static function populateRoomDisplayNames(r:OnlineRoomData)
	{
		if (r == null || r.members == null) return;
		var guestCounts:Map<String, Int> = new Map();
		for (m in r.members)
		{
			if (m == null) continue;
			var hasExplicit:Bool = (m.displayName != null && m.displayName.trim().length > 0);
			var isAcc:Bool = (m.isAccount != null) ? (m.isAccount == true) : (m.id == myId && isLoggedIn());
			m.isAccount = isAcc;
			if (!hasExplicit)
			{
				var base:String = stripNamePrefix(m.name);
				if (base.length == 0) base = 'Player';
				if (isAcc)
				{
					m.displayName = '@' + base;
				}
				else
				{
					var key = base.toLowerCase();
					var cnt:Int = (guestCounts.exists(key) ? guestCounts.get(key) : 0) + 1;
					guestCounts.set(key, cnt);
					m.displayName = cnt > 1 ? ('~' + base + ' (' + cnt + ')') : ('~' + base);
				}
			}
		}
	}

	public static function registerAccount(username:String, password:String)
	{
		if (isLanMode)
		{
			if (onAuthError != null) onAuthError('Switch to Online mode to use accounts.');
			return;
		}
		var u = username != null ? username.trim() : '';
		var p = password != null ? password : '';
		var sendReq = function()
		{
			sendJson({t: 'authRegister', username: u, password: p});
		};
		if (connected) sendReq();
		else connectAuto(sendReq);
	}

	public static function loginAccount(username:String, password:String)
	{
		if (isLanMode)
		{
			if (onAuthError != null) onAuthError('Switch to Online mode to use accounts.');
			return;
		}
		var u = username != null ? username.trim() : '';
		var p = password != null ? password : '';
		var sendReq = function()
		{
			sendJson({t: 'authLogin', username: u, password: p});
		};
		if (connected) sendReq();
		else connectAuto(sendReq);
	}

	public static function logoutAccount()
	{
		var tok = getSavedAuthToken();
		clearSavedAuth();
		backend.ClientPrefs.saveSettings();
		account = null;
		friends = [];
		incomingRequests = [];
		outgoingRequests = [];
		pendingInvite = null;
		OnlineServerExt.resetSession(false);
		if (connected && !isLanMode)
			sendJson({t: 'authLogout', token: tok != null ? tok : '', guestName: getNickname()});
		if (onAccountUpdated != null) onAccountUpdated();
		if (onFriendsUpdated != null) onFriendsUpdated();
		OnlineServerExt.resetSession(true);
	}

	public static function changePassword(currentPassword:String, newPassword:String)
	{
		if (isLanMode || !isLoggedIn())
		{
			if (onAuthError != null) onAuthError('Sign in first to change your password.');
			return;
		}
		var cur = currentPassword != null ? currentPassword : '';
		var nw = newPassword != null ? newPassword : '';
		var sendReq = function()
		{
			sendJson({t: 'authChangePassword', currentPassword: cur, newPassword: nw});
		};
		if (connected) sendReq();
		else connectAuto(sendReq);
	}

	public static function setRecoveryEmail(email:String, currentPassword:String)
	{
		if (isLanMode || !isLoggedIn())
		{
			if (onEmailResult != null) onEmailResult(false, 'Sign in first to update your recovery email.');
			return;
		}
		var em = email != null ? email.trim() : '';
		var cur = currentPassword != null ? currentPassword : '';
		var sendReq = function()
		{
			sendJson({t: 'authSetEmail', email: em, currentPassword: cur});
		};
		if (connected) sendReq();
		else connectAuto(sendReq);
	}

	public static function requestPasswordResetCode(identifier:String)
	{
		if (isLanMode)
		{
			if (onResetResult != null) onResetResult(false, 'error', 'Password recovery is only available in Global Online mode.');
			return;
		}
		var id = identifier != null ? identifier.trim() : '';
		var sendReq = function()
		{
			sendJson({t: 'authRequestResetCode', identifier: id});
		};
		if (connected) sendReq();
		else connectAuto(sendReq);
	}

	public static function resetPasswordWithCode(identifier:String, code:String, newPassword:String)
	{
		if (isLanMode)
		{
			if (onResetResult != null) onResetResult(false, 'error', 'Password recovery is only available in Global Online mode.');
			return;
		}
		var id = identifier != null ? identifier.trim() : '';
		var cd = code != null ? code.trim() : '';
		var nw = newPassword != null ? newPassword : '';
		var sendReq = function()
		{
			sendJson({t: 'authResetPasswordWithCode', identifier: id, code: cd, newPassword: nw});
		};
		if (connected) sendReq();
		else connectAuto(sendReq);
	}

	public static function updateBio(bio:String)
	{
		if (isLanMode || !isLoggedIn()) return;
		var clean = bio != null ? bio.replace('\r', ' ').replace('\n', ' ').trim() : '';
		if (clean.length > 200) clean = clean.substr(0, 200);
		if (connected)
			sendJson({t: 'updateBio', bio: clean});
		else
			connectAuto(function() sendJson({t: 'updateBio', bio: clean}));
	}

	public static function uploadAvatar(base64Data:String, mime:String = 'image/jpeg')
	{
		if (isLanMode || !isLoggedIn()) return;
		if (base64Data == null || base64Data.length == 0) return;
		var payload = {t: 'uploadAvatar', data: base64Data, mime: mime};
		if (connected) sendJson(payload);
		else connectAuto(function() sendJson(payload));
	}

	public static function removeAvatar()
	{
		if (isLanMode || !isLoggedIn()) return;
		var payload = {t: 'removeAvatar'};
		if (connected) sendJson(payload);
		else connectAuto(function() sendJson(payload));
	}

	public static function requestUserProfile(username:String)
	{
		if (isLanMode || username == null) return;
		var u = username.trim();
		if (u.startsWith('@')) u = u.substr(1).trim();
		if (u.length < 3) return;
		if (connected)
			sendJson({t: 'getProfile', username: u});
		else
			connectAuto(function() sendJson({t: 'getProfile', username: u}));
	}

	static var _bugReportSeq:Int = 0;
	static var _bugReportCompletedSeq:Int = 0;

	public static function reportUser(target:String, reason:String, ?targetPeerId:String = '', ?targetSkin:String = '', ?skinEvidenceB64:String = '')
	{
		if (isLanMode)
		{
			if (onReportResult != null)
				onReportResult(false, 'user', 'Player reports are only available in Global Online mode.');
			return;
		}
		var t = target != null ? target.trim() : '';
		var r = reason != null ? reason.replace('\r', ' ').replace('\n', ' ').trim() : '';
		var pid = targetPeerId != null ? targetPeerId.trim() : '';
		var sk = targetSkin != null ? targetSkin.trim() : '';
		var ev = skinEvidenceB64 != null ? skinEvidenceB64.trim() : '';
		var sendReq = function()
		{
			var payload:Dynamic = {t: 'reportUser', target: t, reason: r};
			if (pid.length > 0) payload.targetPeerId = pid;
			if (sk.length > 0) payload.targetSkin = sk;
			if (ev.length > 0) payload.skinEvidenceB64 = ev;
			if (!sendJson(payload))
			{
				if (onReportResult != null)
					onReportResult(false, 'user', 'Could not reach the server. Please try again.');
			}
		};
		if (connected) sendReq();
		else connectAuto(sendReq);
	}

	#if sys
	static function resolveBugReportHost():{host:String, port:Int, useTls:Bool}
	{
		var raw:String = getConnectedHttpBaseUrl();
		var useTls = true;
		var host = '';
		var port = 443;
		for (candidate in [raw, DEFAULT_SERVER_URL])
		{
			if (candidate == null || candidate.trim().length == 0) continue;
			var u = candidate.trim();
			useTls = !(u.startsWith('ws://') || u.startsWith('http://'));
			var idx = u.indexOf('://');
			if (idx >= 0) u = u.substr(idx + 3);
			var slash = u.indexOf('/');
			if (slash >= 0) u = u.substr(0, slash);
			var colon = u.indexOf(':');
			if (colon >= 0)
			{
				var hPart = u.substr(0, colon).trim();
				var pPart = Std.parseInt(u.substr(colon + 1));
				if (hPart.length > 0 && hPart != '127.0.0.1' && hPart != 'localhost')
				{
					host = hPart;
					port = (pPart != null && pPart > 0) ? pPart : (useTls ? 443 : 80);
					break;
				}
			}
			else if (u.length > 0 && u != '127.0.0.1' && u != 'localhost')
			{
				host = u;
				port = useTls ? 443 : 80;
				break;
			}
		}
		return {host: host, port: port, useTls: useTls};
	}

	static function postBugReportHttpAsync(seq:Int, payloadStr:String, endpointPath:String = '/api/bug-report', silent:Bool = false)
	{
		sys.thread.Thread.create(function()
		{
			var okPost = false;
			var msgRes = 'Could not send bug report right now. Please try again.';
			var target = resolveBugReportHost();
			var sock:sys.net.Socket = null;
			try
			{
				var bodyBytes = haxe.io.Bytes.ofString(payloadStr);
				if (target.useTls)
				{
					var tls = new sys.ssl.Socket();
					tls.verifyCert = false;
					tls.setHostname(target.host);
					tls.setTimeout(8.0);
					tls.connect(new sys.net.Host(target.host), target.port);
					tls.handshake();
					sock = tls;
				}
				else
				{
					sock = new sys.net.Socket();
					sock.setTimeout(8.0);
					sock.connect(new sys.net.Host(target.host), target.port);
				}

				var hostHdr = (target.port == 443 || target.port == 80) ? target.host : '${target.host}:${target.port}';
				var req = 'POST $endpointPath HTTP/1.0\r\n'
					+ 'Host: $hostHdr\r\n'
					+ 'User-Agent: UliEngine/${states.MainMenuState.ulisegasVersion}\r\n'
					+ 'Content-Type: application/json\r\n'
					+ 'Content-Length: ${bodyBytes.length}\r\n'
					+ 'Connection: close\r\n\r\n';
				var hdrBytes = haxe.io.Bytes.ofString(req);
				sock.output.writeFullBytes(hdrBytes, 0, hdrBytes.length);
				sock.output.writeFullBytes(bodyBytes, 0, bodyBytes.length);
				sock.output.flush();

				var buf = new haxe.io.BytesBuffer();
				var chunk = haxe.io.Bytes.alloc(2048);
				try
				{
					while (true)
					{
						var n = sock.input.readBytes(chunk, 0, chunk.length);
						if (n <= 0) break;
						buf.addBytes(chunk, 0, n);
						if (buf.length > 65536) break;
					}
				}
				catch (_:Dynamic) {}
				try { sock.close(); } catch (_:Dynamic) {}

				var raw = buf.getBytes().toString();
				var sep = raw.indexOf('\r\n\r\n');
				if (sep >= 0)
				{
					var bodyStr = raw.substr(sep + 4).trim();
					var parsed:Dynamic = null;
					try { parsed = haxe.Json.parse(bodyStr); } catch (_:Dynamic) {}
					if (parsed != null && parsed.ok == true)
					{
						okPost = true;
						msgRes = 'Bug report sent. Thank you!';
					}
					else if (parsed != null && parsed.error != null)
					{
						msgRes = Std.string(parsed.error);
					}
					else if (raw.indexOf(' 200 ') >= 0 || raw.indexOf(' 201 ') >= 0)
					{
						okPost = true;
						msgRes = 'Bug report sent. Thank you!';
					}
				}
			}
			catch (e:Dynamic)
			{
				try { if (sock != null) sock.close(); } catch (_:Dynamic) {}
				msgRes = 'Connection timed out. Please try again.';
			}
			if (!silent)
			{
				runOnMain(function()
				{
					if (_bugReportCompletedSeq >= seq) return;
					_bugReportCompletedSeq = seq;
					if (onReportResult != null) onReportResult(okPost, 'bug', msgRes);
				});
			}
		});
	}
	#end

	public static function submitInGameBugReport(comment:String, ?details:String = '')
	{
		var cleanComment = comment != null ? comment.trim() : '';
		var cleanDetails = details != null ? details.trim() : '';
		var plat = #if android 'Android' #elseif windows 'Windows' #elseif linux 'Linux' #elseif mac 'macOS' #else 'Desktop' #end;
		var seq:Int = ++_bugReportSeq;
		var reporterStr = isLoggedIn() && account != null ? ('@' + account.username) : ('~' + getNickname());
		var httpPayload = haxe.Json.stringify({
			version: states.MainMenuState.ulisegasVersion,
			platform: plat,
			reporter: reporterStr,
			kind: 'bug',
			comment: cleanComment,
			crashLog: cleanDetails.length > 0 ? cleanDetails : cleanComment
		});

		if (connected && !isLanMode)
		{
			var sentWs = sendJson({
				t: 'submitBugReport',
				version: states.MainMenuState.ulisegasVersion,
				platform: plat,
				comment: cleanComment,
				details: cleanDetails,
				kind: 'bug'
			});
			if (sentWs)
			{
				#if sys
				// automatic HTTPS fallback if WebSocket does not answer within 3.5s
				sys.thread.Thread.create(function()
				{
					Sys.sleep(3.5);
					if (_bugReportCompletedSeq < seq)
						postBugReportHttpAsync(seq, httpPayload);
				});
				#end
				return;
			}
		}

		#if sys
		postBugReportHttpAsync(seq, httpPayload);
		#else
		if (onReportResult != null)
			onReportResult(false, 'bug', 'Bug reporting requires network socket support.');
		#end
	}

	public static function isLocalSpectator():Bool
	{
		if (isPassiveSpectator()) return true;
		var me = getLocalPlayer();
		return (me != null && me.isSpectator);
	}

	public static function isPassiveSpectator():Bool
	{
		if (room == null || room.members == null || myId == null || myId.length == 0) return false;
		for (m in room.members)
		{
			if (m.id == myId) return m.noSync == true;
		}
		return false;
	}

	public static function connectQuietMain()
	{
		if (!backend.ClientPrefs.data.onlineTermsAccepted) return;
		if (isLanMode || connected || connecting || _autoBlocked) return;
		var nowSec = localMonotonicMs() / 1000.0;
		if (nowSec < _autoRetryAfterSec) return;
		connectAuto(null, true);
	}

	public static function requestFriendsList()
	{
		if (connected && !isLanMode && isLoggedIn())
			sendJson({t: 'friendsList'});
	}

	public static function sendFriendRequest(username:String)
	{
		if (!connected || isLanMode || !isLoggedIn()) return;
		var u = username != null ? username.trim() : '';
		if (u.length > 0) sendJson({t: 'friendAdd', username: u});
	}

	public static function acceptFriendRequest(username:String)
	{
		if (!connected || isLanMode || !isLoggedIn()) return;
		sendJson({t: 'friendAccept', username: username});
	}

	public static function declineFriendRequest(username:String)
	{
		if (!connected || isLanMode || !isLoggedIn()) return;
		sendJson({t: 'friendDecline', username: username});
	}

	public static function removeFriend(username:String)
	{
		if (!connected || isLanMode || !isLoggedIn()) return;
		sendJson({t: 'friendRemove', username: username});
	}

	public static function isUserFriend(username:String):Bool
	{
		if (username == null || username.trim().length == 0 || friends == null) return false;
		var low = username.trim().toLowerCase();
		for (f in friends)
		{
			if (f != null && f.username != null && f.username.trim().toLowerCase() == low)
				return true;
		}
		return false;
	}

	public static function inviteFriendToRoom(username:String)
	{
		if (!connected || isLanMode || !isLoggedIn() || room == null) return;
		sendJson({t: 'friendInvite', username: username});
	}

	public static function clearPendingInvite()
	{
		pendingInvite = null;
	}

	public static function areInvitesSilenced():Bool
	{
		return invitesSilencedUntilMs > localMonotonicMs();
	}

	public static function silenceAllInvitesForMinutes(minutes:Float = 5.0)
	{
		var durMs = (minutes > 0 ? minutes : 5.0) * 60000.0;
		invitesSilencedUntilMs = localMonotonicMs() + durMs;
		pendingInvite = null;
	}

	public static function setNickname(name:String)
	{
		var clean = stripNamePrefix(name).substr(0, 24).trim();
		if (clean.length == 0) return;
		backend.ClientPrefs.data.onlineNickname = clean;
		backend.ClientPrefs.saveSettings();
		if (connected) sendJson({t: 'setName', name: clean});
	}

	public static function getSkin():String
	{
		var sk = backend.ClientPrefs.data.onlineSkin;
		return sk != null ? sk.trim() : '';
	}

	public static function hasActiveRoomTransfer():Bool
	{
		#if sys
		if (OnlineModSync.isAnyTransferActive() || OnlineP2PTransfer.hasActiveSession())
			return true;
		#end
		if (pendingModPrompt != null)
			return true;
		if (room != null && room.members != null)
		{
			for (m in room.members)
			{
				if (m != null && (m.modState == 'downloading' || m.modState == 'need_confirm'))
					return true;
			}
		}
		return false;
	}

	public static function setSkin(skin:String)
	{
		var clean = skin != null ? skin.trim().substr(0, 64) : '';
		var changed = (backend.ClientPrefs.data.onlineSkin != clean);
		backend.ClientPrefs.data.onlineSkin = clean;
		backend.ClientPrefs.data.soloSkin = clean;
		backend.ClientPrefs.saveSettings();
		_cachedMySkinVanillaKey = '__UNINIT__';
		#if sys
		OnlineCharPreviewUtil.invalidateSkinSourceCache();
		#end
		if (connected)
		{
			sendJson({t: 'setSkin', skin: clean, allowCharSwap: getAllowCharSwap(), muteSingSounds: getMuteOwnSingSounds()});
			#if sys
			publishOwnPeerSkinIfNeeded(true);
			#end
			// refresh manifest only when no transfer/handshake/prompt is active anywhere in the room
			// so changing skins mid-sync never cancels or restarts ongoing downloads
			var streamBusy:Bool = hasActiveRoomTransfer();
			if (changed && clean.length > 0 && isSongProvider() && room != null && room.allowSkins && !inMatch && room.song != null && room.song.trim().length > 0)
			{
				if (streamBusy)
				{
					_lastSyncedSkinsKey = '';
				}
				else
				{
					selectSong(
						room.song,
						(room.songPath != null && room.songPath.length > 0) ? room.songPath : room.song,
						room.diff,
						room.diffList,
						room.isBaseSong ? '' : room.modFolder,
						room.modTitle,
						room.weekName,
						room.syncMode,
						room.streamOptimized,
						room.isCodename,
						null,
						null,
						true
					);
				}
			}
		}
	}

	public static function getAllowCharSwap():Bool
	{
		return backend.ClientPrefs.data != null && backend.ClientPrefs.data.onlineAllowCharSwap == true;
	}

	public static function setAllowCharSwap(allow:Bool)
	{
		if (backend.ClientPrefs.data != null)
		{
			backend.ClientPrefs.data.onlineAllowCharSwap = allow;
			backend.ClientPrefs.saveSettings();
		}
		if (connected) sendJson({t: 'setSkin', skin: getSkin(), allowCharSwap: allow, muteSingSounds: getMuteOwnSingSounds()});
	}

	public static inline function getMuteOwnSingSounds():Bool
	{
		return backend.ClientPrefs.data != null && backend.ClientPrefs.data.onlineMuteOwnSingSounds == true;
	}

	public static function setMuteOwnSingSounds(mute:Bool)
	{
		if (backend.ClientPrefs.data != null)
		{
			backend.ClientPrefs.data.onlineMuteOwnSingSounds = mute;
			backend.ClientPrefs.saveSettings();
		}
		if (connected)
			sendJson({t: 'setSkin', skin: getSkin(), allowCharSwap: getAllowCharSwap(), muteSingSounds: mute});
	}

	static var _sessionHiddenSkinIds:Map<String, Bool> = new Map();
	static var _sessionMutedSkinSoundIds:Map<String, Bool> = new Map();

	static function resolveAccountHideKeyForPlayer(playerId:String):String
	{
		if (playerId == null || playerId.length == 0) return '';
		if (room != null && room.members != null)
		{
			for (m in room.members)
			{
				if (m != null && m.id == playerId)
				{
					if (m.isAccount == true && m.name != null && m.name.trim().length > 0)
						return m.name.trim().toLowerCase().replace('@', '');
					break;
				}
			}
		}
		if (liveScores != null)
		{
			for (row in liveScores)
			{
				if (row != null && row.id == playerId)
				{
					if (row.name != null && row.name.trim().startsWith('@'))
						return row.name.trim().toLowerCase().replace('@', '');
					break;
				}
			}
		}
		return '';
	}

	public static function isPlayerSkinHidden(playerId:String):Bool
	{
		if (playerId == null || playerId.length == 0) return false;
		if (myId != null && playerId == myId) return false;
		if (_sessionHiddenSkinIds.get(playerId) == true) return true;
		var accKey:String = resolveAccountHideKeyForPlayer(playerId);
		if (accKey.length > 0 && backend.ClientPrefs.data.onlineHiddenSkinUsers != null)
		{
			for (u in backend.ClientPrefs.data.onlineHiddenSkinUsers)
				if (u != null && u.toLowerCase() == accKey) return true;
		}
		return false;
	}

	static function isSkinKeyUsedByVisiblePlayer(skinKey:String, ?excludePlayerId:String = ''):Bool
	{
		if (skinKey == null) return false;
		var wantLow = skinKey.trim().toLowerCase();
		if (wantLow.length == 0) return false;

		var mySkinKey:String = OnlineCharPreviewUtil.sanitizeSkinKey(getSkin());
		if (mySkinKey.toLowerCase() == wantLow && (excludePlayerId == null || excludePlayerId != myId))
			return true;

		if (room != null && room.members != null)
		{
			for (m in room.members)
			{
				if (m == null || m.id == null) continue;
				if (excludePlayerId != null && excludePlayerId.length > 0 && m.id == excludePlayerId) continue;
				if (!shouldDisplayPlayerSkin(m.id)) continue;
				if (OnlineCharPreviewUtil.sanitizeSkinKey(m.skin).toLowerCase() == wantLow)
					return true;
			}
		}
		if (liveScores != null)
		{
			for (row in liveScores)
			{
				if (row == null || row.id == null) continue;
				if (excludePlayerId != null && excludePlayerId.length > 0 && row.id == excludePlayerId) continue;
				if (isPlayerSkinHidden(row.id)) continue;
				if (OnlineCharPreviewUtil.sanitizeSkinKey(row.skin).toLowerCase() == wantLow)
					return true;
			}
		}
		return false;
	}

	static function purgeHiddenPlayerSkinCache(playerId:String)
	{
		#if sys
		if (playerId == null || playerId.length == 0) return;
		var skinIds:Array<String> = [];
		if (room != null && room.members != null)
		{
			for (m in room.members)
				if (m != null && m.id == playerId && m.skin != null && m.skin.trim().length > 0 && skinIds.indexOf(m.skin.trim()) < 0)
					skinIds.push(m.skin.trim());
		}
		if (liveScores != null)
		{
			for (row in liveScores)
				if (row != null && row.id == playerId && row.skin != null && row.skin.trim().length > 0 && skinIds.indexOf(row.skin.trim()) < 0)
					skinIds.push(row.skin.trim());
		}
		for (rawSkin in skinIds)
		{
			if (OnlineCharPreviewUtil.isBaseVanillaCharacter(rawSkin)) continue;
			var sKey:String = OnlineCharPreviewUtil.sanitizeSkinKey(rawSkin);
			if (sKey.length == 0) continue;
			if (!isSkinKeyUsedByVisiblePlayer(sKey, playerId))
				OnlineModSync.purgeCachedSkin(sKey);
		}
		#end
	}

	public static function setPlayerSkinHidden(playerId:String, hide:Bool):Bool
	{
		if (playerId == null || playerId.length == 0) return false;
		if (myId != null && playerId == myId) return false;
		if (hide)
			_sessionHiddenSkinIds.set(playerId, true);
		else
			_sessionHiddenSkinIds.remove(playerId);

		var accKey:String = resolveAccountHideKeyForPlayer(playerId);
		if (accKey.length > 0)
		{
			if (backend.ClientPrefs.data.onlineHiddenSkinUsers == null)
				backend.ClientPrefs.data.onlineHiddenSkinUsers = [];
			var list = backend.ClientPrefs.data.onlineHiddenSkinUsers;
			var filtered:Array<String> = [];
			for (u in list)
				if (u != null && u.trim().length > 0 && u.toLowerCase() != accKey) filtered.push(u.toLowerCase());
			if (hide)
			{
				filtered.push(accKey);
				if (filtered.length > 200) filtered.shift();
			}
			backend.ClientPrefs.data.onlineHiddenSkinUsers = filtered;
			backend.ClientPrefs.saveSettings();
		}
		if (hide)
		{
			purgeHiddenPlayerSkinCache(playerId);
			clearRequestedPeerSkinKeysForOwner(playerId);
			#if sys
			OnlineCharPreviewUtil.invalidateSkinSourceCache();
			#end
		}
		else
		{
			clearRequestedPeerSkinKeysForOwner(playerId);
			#if sys
			OnlineCharPreviewUtil.invalidateSkinSourceCache();
			#end
			peerSkinVersion++;
		}
		sendClientPresenceFlags(true);
		#if sys
		if (!hide && room != null && room.allowSkins)
		{
			var known = _knownPeerSkinManifests.get(playerId);
			if (known != null)
			{
				var knownSkin:String = known.skin != null ? Std.string(known.skin).trim().toLowerCase() : '';
				var curSkin:String = getPlayerSkin(playerId).toLowerCase();
				if (knownSkin.length > 0 && curSkin == knownSkin)
					handlePeerSkinAvailable(known);
				else if (curSkin.length == 0 || curSkin != knownSkin)
					_knownPeerSkinManifests.remove(playerId);
			}
		}
		#end
		return hide;
	}

	public static function togglePlayerSkinHidden(playerId:String):Bool
	{
		return setPlayerSkinHidden(playerId, !isPlayerSkinHidden(playerId));
	}

	public static function isPlayerSkinSoundMuted(playerId:String):Bool
	{
		if (playerId == null || playerId.length == 0) return false;
		if (myId != null && playerId == myId) return false;
		if (_sessionMutedSkinSoundIds.get(playerId) == true) return true;
		var accKey:String = resolveAccountHideKeyForPlayer(playerId);
		if (accKey.length > 0 && backend.ClientPrefs.data.onlineMutedSkinSoundUsers != null)
		{
			for (u in backend.ClientPrefs.data.onlineMutedSkinSoundUsers)
				if (u != null && u.toLowerCase() == accKey) return true;
		}
		return false;
	}

	public static function setPlayerSkinSoundMuted(playerId:String, mute:Bool):Bool
	{
		if (playerId == null || playerId.length == 0) return false;
		if (myId != null && playerId == myId) return false;
		if (mute)
			_sessionMutedSkinSoundIds.set(playerId, true);
		else
			_sessionMutedSkinSoundIds.remove(playerId);

		var accKey:String = resolveAccountHideKeyForPlayer(playerId);
		if (accKey.length > 0)
		{
			if (backend.ClientPrefs.data.onlineMutedSkinSoundUsers == null)
				backend.ClientPrefs.data.onlineMutedSkinSoundUsers = [];
			var filtered:Array<String> = [];
			for (u in backend.ClientPrefs.data.onlineMutedSkinSoundUsers)
				if (u != null && u.trim().length > 0 && u.toLowerCase() != accKey) filtered.push(u.toLowerCase());
			if (mute)
			{
				filtered.push(accKey);
				if (filtered.length > 200) filtered.shift();
			}
			backend.ClientPrefs.data.onlineMutedSkinSoundUsers = filtered;
			backend.ClientPrefs.saveSettings();
		}
		return mute;
	}

	public static function togglePlayerSkinSoundMuted(playerId:String):Bool
	{
		return setPlayerSkinSoundMuted(playerId, !isPlayerSkinSoundMuted(playerId));
	}

	public static function shouldPlayPlayerSkinSound(playerId:String, isSingSound:Bool = false):Bool
	{
		if (backend.ClientPrefs.data == null || !backend.ClientPrefs.data.onlineCharSounds)
			return false;
		var isLocal:Bool = (playerId == null || playerId.length == 0 || (myId != null && playerId == myId));
		if (isLocal)
			return !(isSingSound && getMuteOwnSingSounds());
		if (!shouldDisplayPlayerSkin(playerId))
			return false;
		if (isPlayerSkinSoundMuted(playerId))
			return false;
		if (isSingSound && room != null && room.members != null)
		{
			for (m in room.members)
				if (m != null && m.id == playerId)
					return m.muteSingSounds != true;
		}
		return true;
	}

	public static inline function areCustomSkinsVisible():Bool
		return backend.ClientPrefs.data.onlineCustomSkins;

	public static function getPlayerSkin(playerId:String):String
	{
		if (playerId == null || playerId.length == 0) return '';
		if (myId != null && playerId == myId) return getSkin().trim();
		if (room != null && room.members != null)
		{
			for (m in room.members)
				if (m != null && m.id == playerId && m.skin != null)
					return m.skin.trim();
		}
		if (liveScores != null)
		{
			for (row in liveScores)
				if (row != null && row.id == playerId && row.skin != null)
					return row.skin.trim();
		}
		return '';
	}

	public static function shouldDisplayPlayerSkin(playerId:String):Bool
	{
		if (playerId != null && myId != null && playerId == myId) return true;
		if (isPlayerSkinHidden(playerId)) return false;
		if (!backend.ClientPrefs.data.onlineCustomSkins)
		{
			#if sys
			var sk:String = getPlayerSkin(playerId);
			if (sk.length > 0 && OnlineCharPreviewUtil.isBaseVanillaCharacter(sk))
				return true;
			#end
			return false;
		}
		return true;
	}

	public static function shouldBlockCharSwapForSide(bfSide:Bool):Bool
	{
		if (!isInMatch() || !matchAllowSkins) return false;
		for (row in liveScores)
		{
			if (row != null && row.bfSide == bfSide && row.slotIndex == 0)
			{
				if (row.id == myId && getAllowCharSwap()) continue;
				var hasSkin:Bool = (row.skin != null && row.skin.trim().length > 0);
				if (hasSkin && shouldDisplayPlayerSkin(row.id))
					return true;
			}
		}
		return false;
	}

	public static function setPickingSkin(picking:Bool)
	{
		if (connected && room != null && !inMatch)
			sendJson({t: 'skinPicking', picking: picking});
	}

	static function ensureDefaultServerChain()
	{
		if (_cloudServerChain == null || _cloudServerChain.length == 0)
			_cloudServerChain = [DEFAULT_SERVER_URL];
		if (SECONDARY_SERVER_URL.length > 0 && !_cloudServerChain.contains(SECONDARY_SERVER_URL))
			_cloudServerChain.push(SECONDARY_SERVER_URL);
	}

	public static function normalizeServerUrl(raw:String):String
	{
		if (raw == null) return '';
		var s = raw.trim();
		while (s.endsWith('/')) s = s.substr(0, s.length - 1);
		if (s.length == 0) return '';
		var low = s.toLowerCase();
		if (low.startsWith('https://')) s = 'wss://' + s.substr(8);
		else if (low.startsWith('http://')) s = 'ws://' + s.substr(7);
		else if (!low.startsWith('ws://') && !low.startsWith('wss://'))
			s = (s.indexOf(':') >= 0 && !s.startsWith('[')) ? ('ws://' + s) : ('wss://' + s);
		while (s.endsWith('/')) s = s.substr(0, s.length - 1);
		return s;
	}

	public static inline function getCustomServerUrl():String
	{
		return (backend.ClientPrefs.data != null && backend.ClientPrefs.data.onlineServerUrl != null)
			? normalizeServerUrl(backend.ClientPrefs.data.onlineServerUrl)
			: '';
	}

	public static inline function hasCustomServerUrl():Bool
	{
		return getCustomServerUrl().length > 0;
	}

	public static function isOfficialServer(?url:String):Bool
	{
		return isOfficialServerUrl(url);
	}

	static function isOfficialServerUrl(?url:String):Bool
	{
		var target:String = normalizeServerUrl((url != null && url.length > 0) ? url : getServerUrl()).toLowerCase();
		if (target.length == 0) return true;
		if (target == normalizeServerUrl(DEFAULT_SERVER_URL).toLowerCase()) return true;
		if (SECONDARY_SERVER_URL.length > 0 && target == normalizeServerUrl(SECONDARY_SERVER_URL).toLowerCase()) return true;
		return false;
	}

	static function getAuthStorageKey(?url:String):String
	{
		var target:String = normalizeServerUrl((url != null && url.length > 0) ? url : getServerUrl()).toLowerCase();
		return isOfficialServerUrl(target) ? '__official__' : target;
	}

	public static function getSavedAuthToken(?url:String):String
	{
		if (backend.ClientPrefs.data == null) return '';
		var key = getAuthStorageKey(url);
		if (key == '__official__')
			return backend.ClientPrefs.data.onlineAuthToken != null ? backend.ClientPrefs.data.onlineAuthToken.trim() : '';
		var map = backend.ClientPrefs.data.onlineServerAuthTokens;
		if (map != null && Reflect.hasField(map, key))
		{
			var v = Reflect.field(map, key);
			return v != null ? Std.string(v).trim() : '';
		}
		return '';
	}

	public static function getSavedAuthUser(?url:String):String
	{
		if (backend.ClientPrefs.data == null) return '';
		var key = getAuthStorageKey(url);
		if (key == '__official__')
			return backend.ClientPrefs.data.onlineAuthUser != null ? backend.ClientPrefs.data.onlineAuthUser.trim() : '';
		var map = backend.ClientPrefs.data.onlineServerAuthUsers;
		if (map != null && Reflect.hasField(map, key))
		{
			var v = Reflect.field(map, key);
			return v != null ? Std.string(v).trim() : '';
		}
		return '';
	}

	static function setSavedAuth(token:String, user:String, ?url:String)
	{
		if (backend.ClientPrefs.data == null) return;
		var key = getAuthStorageKey(url);
		if (key == '__official__')
		{
			if (token != null) backend.ClientPrefs.data.onlineAuthToken = token;
			if (user != null) backend.ClientPrefs.data.onlineAuthUser = user;
			return;
		}
		if (backend.ClientPrefs.data.onlineServerAuthTokens == null) backend.ClientPrefs.data.onlineServerAuthTokens = {};
		if (backend.ClientPrefs.data.onlineServerAuthUsers == null) backend.ClientPrefs.data.onlineServerAuthUsers = {};
		if (token != null) Reflect.setField(backend.ClientPrefs.data.onlineServerAuthTokens, key, token);
		if (user != null) Reflect.setField(backend.ClientPrefs.data.onlineServerAuthUsers, key, user);
	}

	static function clearSavedAuth(?url:String)
	{
		setSavedAuth('', '', url);
	}

	public static function getServerUrl():String
	{
		var custom = getCustomServerUrl();
		if (custom.length > 0) return custom;
		ensureDefaultServerChain();
		if (_activeServerIdx >= 0 && _activeServerIdx < _cloudServerChain.length)
			return _cloudServerChain[_activeServerIdx];
		if (_resolvedCloudUrl.length > 0) return _resolvedCloudUrl;
		return DEFAULT_SERVER_URL;
	}

	public static function getConnectedHttpBaseUrl():String
	{
		var raw:String = getServerUrl();
		var lowRaw:String = raw != null ? raw.trim().toLowerCase() : '';
		if (lowRaw.length == 0 || isLanMode)
			raw = DEFAULT_SERVER_URL;
		raw = raw.trim();
		while (raw.endsWith('/')) raw = raw.substr(0, raw.length - 1);
		if (raw.startsWith('wss://')) return 'https://' + raw.substr(6);
		if (raw.startsWith('ws://')) return 'http://' + raw.substr(5);
		return raw;
	}

	public static function syncConnectedServerToNative():Void
	{
		#if android
		try
		{
			var setFn = lime.system.JNI.createStaticMethod(
				'com/ulisegas/ulisegasengine/MainActivity',
				'setConnectedServerUrl',
				'(Ljava/lang/String;)V'
			);
			setFn(getConnectedHttpBaseUrl());
		}
		catch (_:Dynamic) {}
		#end
	}

	public static function setCustomServerUrl(rawUrl:String, ?afterConnected:Void->Void)
	{
		var clean = normalizeServerUrl(rawUrl);
		backend.ClientPrefs.data.onlineServerUrl = clean;
		backend.ClientPrefs.saveSettings();
		_activeServerIdx = 0;
		_resolvedCloudUrl = (clean.length > 0) ? clean : DEFAULT_SERVER_URL;
		syncConnectedServerToNative();
		isLanMode = false;
		lanConnectedAddress = '';
		account = null;
		friends = [];
		incomingRequests = [];
		outgoingRequests = [];
		pendingInvite = null;
		publicRooms = [];
		room = null;
		OnlineServerExt.resetSession(false);
		OnlineServerInfo.reset(false);
		OnlineVoiceChat.syncAccountConsent(false, 0);
		OnlineAvatarManager.clearRuntimeCaches();
		online.competitive.CompetitiveClient.pendingPopup = null;
		if (onAccountUpdated != null) onAccountUpdated();
		if (onFriendsUpdated != null) onFriendsUpdated();
		if (clean.length > 0)
			connect(clean, afterConnected, false);
		else
			connectAuto(afterConnected, false);
	}

	public static function applyExternalAuthToken(token:String, acc:Dynamic):Void
	{
		var cleanTok = token != null ? token.trim() : '';
		if (cleanTok.length == 0) return;
		var uname:String = (acc != null && acc.username != null) ? Std.string(acc.username).trim() : '';
		setSavedAuth(cleanTok, uname.length > 0 ? uname : null);
		backend.ClientPrefs.saveSettings();
		if (acc != null)
		{
			account = cast acc;
			var vcAcc:Int = (account.voiceConsent != null) ? Std.int(account.voiceConsent) : 0;
			OnlineVoiceChat.syncAccountConsent(true, vcAcc);
		}
		if (connected && !isLanMode)
			sendJson({t: 'authTokenLogin', token: cleanTok});
		if (onAccountUpdated != null) onAccountUpdated();
	}

	public static function connectAuto(?afterConnected:Void->Void, quiet:Bool = false)
	{
		if (!quiet)
		{
			quietMode = false;
			_autoBlocked = false;
		}
		_failoverHopsThisAttempt = 0;
		var custom = getCustomServerUrl();
		if (custom.length > 0)
		{
			connect(custom, afterConnected, quiet);
			return;
		}
		ensureDefaultServerChain();
		var targetUrl:String = getServerUrl();
		// connect immediately to the active cloud server
		connect(targetUrl, afterConnected, quiet);

		#if sys
		var nowSec = Sys.time();
		if (!_serverListProbeOk && (!_serverListProbeStarted || (nowSec - _serverListProbeAt) >= 30.0))
		{
			_serverListProbeStarted = true;
			_serverListProbeAt = nowSec;
			var myEpoch:Int = _connectEpoch;
			sys.thread.Thread.create(function()
			{
				var foundList:Array<String> = fetchOfficialServerUrls();
				runOnMain(function()
				{
					if (foundList == null || foundList.length == 0)
					{
						_serverListProbeStarted = false;
						return;
					}
					_serverListProbeOk = true;
					var prevPrimary:String = (_cloudServerChain.length > 0) ? _cloudServerChain[0] : DEFAULT_SERVER_URL;
					var merged:Array<String> = [];
					for (u in foundList)
						if (u != null && u.length > 0 && !merged.contains(u)) merged.push(u);
					if (SECONDARY_SERVER_URL.length > 0 && !merged.contains(SECONDARY_SERVER_URL))
						merged.push(SECONDARY_SERVER_URL);
					if (!merged.contains(DEFAULT_SERVER_URL))
						merged.push(DEFAULT_SERVER_URL);
					_cloudServerChain = merged;
					if (_activeServerIdx >= _cloudServerChain.length)
						_activeServerIdx = 0;
					_resolvedCloudUrl = _cloudServerChain[_activeServerIdx];
					// only switch if primary in servers.txt actually moved to a different host and we aren't already settled in a room/match
					if (!hasCustomServerUrl() && _activeServerIdx == 0 && _cloudServerChain[0] != prevPrimary && _connectEpoch == myEpoch && !isLanMode && room == null && !inMatch)
					{
						connect(_cloudServerChain[0], afterConnected, quiet);
					}
				});
			});
		}
		#end
	}

	#if sys
	static function fetchOfficialServerUrls():Array<String>
	{
		var out:Array<String> = [];
		try
		{
			var sock = new sys.ssl.Socket();
			sock.verifyCert = false;
			sock.setHostname(SERVERS_LIST_HOST);
			sock.setTimeout(5.0);
			sock.connect(new sys.net.Host(SERVERS_LIST_HOST), 443);
			sock.handshake();

			var req = 'GET $SERVERS_LIST_PATH HTTP/1.1\r\n'
				+ 'Host: $SERVERS_LIST_HOST\r\n'
				+ 'User-Agent: UlisegasEngine/2.1\r\n'
				+ 'Connection: close\r\n\r\n';
			var reqBytes = Bytes.ofString(req);
			sock.output.writeFullBytes(reqBytes, 0, reqBytes.length);
			sock.output.flush();

			var buf = new haxe.io.BytesBuffer();
			var chunk = Bytes.alloc(2048);
			try
			{
				while (true)
				{
					var n = sock.input.readBytes(chunk, 0, chunk.length);
					if (n <= 0) break;
					buf.addBytes(chunk, 0, n);
					if (buf.length > 16384) break;
				}
			}
			catch (_:Dynamic) {}
			try { sock.close(); } catch (_:Dynamic) {}

			var resp = buf.getBytes().toString();
			var sep = resp.indexOf('\r\n\r\n');
			if (sep >= 0)
			{
				var body = resp.substr(sep + 4);
				for (line in body.split('\n'))
				{
					var t = line.trim();
					if (t.length > 0 && !t.startsWith('#') && (t.startsWith('wss://') || t.startsWith('ws://')) && !out.contains(t))
						out.push(t);
				}
			}
		}
		catch (_:Dynamic) {}
		if (out.length == 0)
			out.push(DEFAULT_SERVER_URL);
		return out;
	}
	#end

	public static function runOnMain(fn:Void->Void, ?pos:haxe.PosInfos)
	{
		if (fn == null) return;
		#if sys
		_mainQueueMutex.acquire();
		if (_mainQueue.length >= 4096)
			_mainQueue.shift();
		_mainQueue.push({fn: fn, pos: pos});
		_mainQueueMutex.release();
		#else
		fn();
		#end
	}

	public static function connect(?url:String, ?afterConnected:Void->Void, quiet:Bool = false)
	{
		var targetUrl = (url != null && url.trim().length > 0) ? url.trim() : getServerUrl();
		syncConnectedServerToNative();

		if (connected && ws != null && ws.url == targetUrl)
		{
			if (!quiet) quietMode = false;
			if (afterConnected != null) afterConnected();
			return;
		}

		_connectEpoch++;
		var preserveLanAddr:String = isLanMode ? lanConnectedAddress : '';
		disconnectQuietly(!isHostingLanServer);
		quietMode = quiet;
		if (!quiet) _autoBlocked = false;
		if (isLanMode && preserveLanAddr.length > 0)
			lanConnectedAddress = preserveLanAddr;
		#if sys
		if (!isLanMode)
		{
			OnlineP2PTransfer.prewarmStunCache();
			var infoEpoch:Int = _connectEpoch;
			var infoBase:String = getConnectedHttpBaseUrl();
			OnlineServerInfo.fetchAsync(infoBase, function(info) {
				if (infoEpoch != _connectEpoch || isLanMode) return;
				if (info != null && !OnlineServerInfo.supportsWebSocket() && OnlineServerInfo.supportsHttpPoll())
					startHttpPollTransport(infoBase, targetUrl);
			});
			var healthUrl = targetUrl;
			if (StringTools.startsWith(healthUrl, 'wss://')) healthUrl = 'https://' + healthUrl.substr(6);
			else if (StringTools.startsWith(healthUrl, 'ws://')) healthUrl = 'http://' + healthUrl.substr(5);
			if (StringTools.endsWith(healthUrl, '/')) healthUrl = healthUrl.substr(0, healthUrl.length - 1);
			healthUrl += '/health';
			sys.thread.Thread.create(function()
			{
				try
				{
					var req = new haxe.Http(healthUrl);
					req.cnxTimeout = 4;
					req.onData = function(_) {};
					req.onError = function(_) {};
					req.request(false);
				}
				catch (_:Dynamic) {}
			});
		}
		#end
		connecting = true;
		statusText = isLanMode ? 'Connecting to LAN...' : 'Connecting...';
		lastError = '';
		_pendingConnectAction = afterConnected;
		_pendingRoomJoinedNotify = false;

		ws = new NativeWebSocket(targetUrl);
		ws.onOpen = function()
		{
			statusText = 'Handshaking...';
			sendHelloPacket(targetUrl);
		};
		ws.onText = handleTextMessage;
		ws.onBinary = handleBinaryMessage;
		ws.onError = function(msg:String)
		{
			lastError = msg;
			statusText = 'Connection error';
			ensureDefaultServerChain();
			var canFailoverNow = (!isLanMode && !hasCustomServerUrl() && !connected && !_autoBlocked && _cloudServerChain.length > 1 && _failoverHopsThisAttempt < (_cloudServerChain.length - 1));
			if (!quietMode && !canFailoverNow && onErrorMessage != null) onErrorMessage(msg);
		};
		ws.onClose = function(reason:String)
		{
			var wasConnected = connected;
			var wasInRoom = room != null;
			var wasInMatch = inMatch;
			var savedPendingAction = _pendingConnectAction;
			var savedQuiet = quietMode;
			connected = false;
			connecting = false;
			myId = '';
			serverOnlineCount = 0;
			serverRoomCount = 0;
			_clockSamples = [];
			_serverClockOffsetMs = 0.0;
			_hasServerClockSync = false;
			_burstPingsRemaining = 0;
			_burstPingTimer = 0.0;
			#if sys
			if (inMatch) OnlineModSync.addTechLog('NET', 'Match reset: disconnect');
			#end
			room = null;
			inMatch = false;
			pendingModPrompt = null;
			_lastCancelledPrompt = null;
			_pendingConnectAction = null;
			_pendingRoomJoinedNotify = false;
			_pendingPassiveMatchData = null;
			_passiveSyncUnavailable = false;
			_silentHostTids.clear();
			_guestSeedTids.clear();
			_activeDownloadIsGuestSeed = false;
			_silentP2pRetryCount = 0;
			OnlineServerExt.resetSession(false);

			backend.Mods.onlineModCacheRoot = '';
			backend.Mods.onlineStrictCacheOnly = false; backend.Mods.onlineManifestAllowed = null;
			backend.VSliceModCompat.onlineForceActive = false; backend.CNECompact.onlineForceActive = false;
			restoreMatchShadersOverride();
			#if sys
			OnlineModSync.addTechLog('WS', 'WebSocket closed (reason=$reason, wasInRoom=$wasInRoom, wasInMatch=$wasInMatch, lan=$isLanMode)', true);
			_p2pRetryCount = 0;
			_guestRetryAttempts = 0;
			_p2pRetryEpoch++;
			_guestRetryEpoch++;
			_lastGuestDiffMeta = null;
			resetSyncWatchdogState();
			OnlineVoiceChat.shutdown();
			OnlineModSync.cancelAll();
			OnlineP2PTransfer.cancelAll();
			clearCloudDropQueue();
			#end
			FlxG.autoPause = backend.ClientPrefs.data.autoPause;
			stopLanServer();
			lanConnectedAddress = '';
			var wasLanClose:Bool = isLanMode;
			isLanMode = false;
			statusText = wasLanClose ? 'Local Wi-Fi Ready' : 'Disconnected ($reason)';
			if (!wasLanClose)
			{
				var lowReason = reason != null ? reason.toLowerCase() : '';
				if (lowReason.indexOf('banned') >= 0 || lowReason.indexOf('4003') >= 0 || lowReason.indexOf('outdated') >= 0 || lowReason.indexOf('integrity') >= 0)
					_autoBlocked = true;

				ensureDefaultServerChain();
				if (!_autoBlocked && !hasCustomServerUrl() && !wasConnected && _cloudServerChain.length > 1 && _failoverHopsThisAttempt < (_cloudServerChain.length - 1))
				{
					// primary Render server unavailable, try next configured server
					_failoverHopsThisAttempt++;
					_activeServerIdx = (_activeServerIdx + 1) % _cloudServerChain.length;
					_resolvedCloudUrl = _cloudServerChain[_activeServerIdx];
					var hopUrl:String = _resolvedCloudUrl;
					var hopEpoch:Int = _connectEpoch;
					statusText = 'Switching backup server...';
					_autoRetryAfterSec = (localMonotonicMs() / 1000.0) + 1.2;
					haxe.Timer.delay(function()
					{
						if (_connectEpoch == hopEpoch && !connected && !connecting && !isLanMode && !_autoBlocked)
							connect(hopUrl, savedPendingAction, savedQuiet);
					}, 150);
					return;
				}
				else
				{
					_failoverHopsThisAttempt = 0;
					var backoffDelays = [5.0, 15.0, 45.0, 120.0];
					var delaySec = backoffDelays[Std.int(Math.min(backoffDelays.length - 1, _autoRetryStep))];
					if (_autoRetryStep < backoffDelays.length - 1) _autoRetryStep++;
					_autoRetryAfterSec = (localMonotonicMs() / 1000.0) + delaySec;
				}
			}

			if (onConnectedChanged != null) onConnectedChanged(false);
			if (wasInMatch)
			{
				var discMsg = wasLanClose ? 'Disconnected from LAN host.' : 'Disconnected from server.';
				if (onReturnLobby != null) onReturnLobby(discMsg);
				else
				{
					Paths.playMenuMusic();
					backend.MusicBeatState.switchState(new online.states.OnlineMenuState(discMsg));
				}
			}
			else if (wasInRoom && onLeftRoom != null)
			{
				onLeftRoom(wasLanClose ? 'Disconnected from LAN host.' : 'Disconnected from server.');
			}
		};
		ws.connect();
	}

	public static function disconnect()
	{
		disconnectQuietly(true);
		statusText = isLanMode ? 'Local Wi-Fi Ready' : 'Disconnected';
		if (onConnectedChanged != null) onConnectedChanged(false);
	}

	static function disconnectQuietly(stopHostedLan:Bool = true)
	{
		_hostDropUrlCache.clear();
		_hostDropInFlightMutex.acquire();
		_hostDropInFlight.clear();
		_hostDropInFlightMutex.release();
		_connectEpoch++;
		stopHttpPollTransport();
		#if sys
		OnlineModSync.cancelAll();
		OnlineP2PTransfer.cancelAll();
		clearCloudDropQueue();
		#end
		if (ws != null)
		{
			ws.onOpen = null;
			ws.onText = null;
			ws.onBinary = null;
			ws.onError = null;
			ws.onClose = null;
			ws.close('client_disconnect');
			ws = null;
		}
		resetServerNetPolicy();
		if (stopHostedLan)
		{
			stopLanServer();
			lanConnectedAddress = '';
		}
		connected = false;
		connecting = false;
		myId = '';
		serverOnlineCount = 0;
		serverRoomCount = 0;
		room = null;
		inMatch = false;
		pendingModPrompt = null;
		_lastCancelledPrompt = null;
		_pendingConnectAction = null;
		_pendingRoomJoinedNotify = false;
		clearPeerSkinState();
		var pendingSuggCb = _suggestionReplyCb;
		_suggestionReplyCb = null;
		if (pendingSuggCb != null) pendingSuggCb(true, '');
		OnlineServerExt.resetSession(false);
		backend.Mods.onlineModCacheRoot = '';
		backend.Mods.onlineStrictCacheOnly = false; backend.Mods.onlineManifestAllowed = null;
		backend.VSliceModCompat.onlineForceActive = false; backend.CNECompact.onlineForceActive = false;
		restoreMatchShadersOverride();
		FlxG.autoPause = backend.ClientPrefs.data.autoPause;
	}

	public static function normalizeVersionKey(v:String):String
	{
		if (v == null) return '';
		var s = v.trim().toLowerCase();
		if (s.startsWith('v')) s = s.substr(1);
		return s;
	}

	public static function formatVersionBadge(v:String):String
	{
		var k = normalizeVersionKey(v);
		return k.length > 0 ? ('v' + k) : '';
	}

	public static function isRoomVersionCompatible(roomVer:String):Bool
	{
		var rv = normalizeVersionKey(roomVer);
		if (rv.length == 0) return true;
		var cv = normalizeVersionKey(states.MainMenuState.ulisegasVersion);
		if (cv.length == 0) return true;
		return rv == cv;
	}

	public static function reportDetailedError(title:String, details:String)
	{
		var cleanTitle = (title != null && title.trim().length > 0) ? title.trim() : 'Online Error';
		var cleanDetails = (details != null && details.trim().length > 0) ? details.trim() : cleanTitle;
		lastError = cleanTitle;
		trace('[OnlineManager] ERROR ($cleanTitle):\n$cleanDetails');
		var errLow = (cleanTitle + ' ' + cleanDetails).toLowerCase();
		var isExpectedUserNotice = errLow.indexOf('update required') >= 0
			|| errLow.indexOf('outdated_version') >= 0
			|| errLow.indexOf('version mismatch') >= 0
			|| errLow.indexOf('incompatible version') >= 0
			|| errLow.indexOf('rate_limit') >= 0
			|| errLow.indexOf('too fast') >= 0
			|| errLow.indexOf('wrong password') >= 0
			|| errLow.indexOf('room is full') >= 0
			|| errLow.indexOf('room not found') >= 0;
		if (!isExpectedUserNotice)
			recordDiag('online_err', cleanTitle, cleanDetails);
		if (onDetailedError != null)
		{
			pendingDetailedError = null;
			onDetailedError(cleanTitle, cleanDetails);
		}
		else
		{
			pendingDetailedError = {title: cleanTitle, details: cleanDetails};
			if (onErrorMessage != null) onErrorMessage(cleanTitle);
		}
	}

	static function buildMatchErrorReport(summary:String, song:String, songPath:String, diff:String, modFolder:String, syncMode:String, streamOpt:Bool, isCodename:Bool, isVSlice:Bool, ?err:Dynamic):String
	{
		var lines:Array<String> = [];
		lines.push(summary);
		lines.push('');
		lines.push('--- Diagnostic Context ---');
		var plat = #if android 'Android' #elseif windows 'Windows' #elseif linux 'Linux' #elseif mac 'macOS' #else 'Desktop' #end;
		lines.push('Engine: Uli Engine ${states.MainMenuState.ulisegasVersion} (${backend.UpdateChecker.BUILD_GIT_HASH}) [$plat]');
		lines.push('Song: "$song"  |  Slug: "$songPath"  |  Diff: "$diff"');
		lines.push('Mod Folder: "$modFolder"  |  Sync: $syncMode  |  StreamOpt: $streamOpt');
		lines.push('Engine Mode: isCodename=$isCodename  |  isVSlice=$isVSlice  |  VSliceForce=${backend.VSliceModCompat.onlineForceActive}');
		lines.push('Mods.currentModDirectory: "${backend.Mods.currentModDirectory}"');
		lines.push('Mods.onlineModCacheRoot: "${backend.Mods.onlineModCacheRoot}"');
		lines.push('Mods.onlineStrictCacheOnly: ${backend.Mods.onlineStrictCacheOnly}');
		lines.push('Role: ${isHost() ? "Host" : "Guest"}  |  Provider: ${isSongProvider()}');
		if (err != null)
		{
			lines.push('');
			lines.push('Exception: ' + Std.string(err));
			var stack = haxe.CallStack.toString(haxe.CallStack.exceptionStack());
			if (stack != null && stack.trim().length > 0)
				lines.push('Stack:\n' + stack.trim());
		}
		#if sys
		var inspectRoot:String = (backend.Mods.onlineModCacheRoot != null && backend.Mods.onlineModCacheRoot.length > 0)
			? backend.Mods.onlineModCacheRoot
			: ((modFolder != null && modFolder.length > 0) ? (mobile.StorageUtil.getModsDirectory() + modFolder + '/') : '');
		if (inspectRoot.length > 0)
		{
			lines.push('');
			lines.push('Active Root Exists (${inspectRoot}): ${sys.FileSystem.exists(inspectRoot)}');
			var sampleDirs = ['data', 'data/$songPath', 'data/songs', 'data/songs/$songPath', 'shared/data/songs/$songPath', 'preload/data/songs/$songPath', 'songs/$songPath', 'songs/$songPath/charts'];
			if (song != null && song.length > 0 && song != songPath)
				sampleDirs.push('songs/$song/charts');
			for (sd in sampleDirs)
			{
				var full = inspectRoot + sd;
				if (sys.FileSystem.exists(full) && sys.FileSystem.isDirectory(full))
				{
					try
					{
						var items = sys.FileSystem.readDirectory(full);
						var showSizes = (sd.endsWith('/charts') || sd == 'data/$songPath');
						var formatted:Array<String> = [];
						for (it in items.slice(0, 16))
						{
							if (showSizes)
							{
								var szTag = '';
								try
								{
									var fp = full + '/' + it;
									if (!sys.FileSystem.isDirectory(fp))
										szTag = '(' + sys.FileSystem.stat(fp).size + 'B)';
								}
								catch (_:Dynamic) {}
								formatted.push(it + szTag);
							}
							else formatted.push(it);
						}
						if (items.length > 16) formatted.push('... (+${items.length - 16} more)');
						lines.push('  $sd/: [' + formatted.join(', ') + ']');
					}
					catch (_:Dynamic) {}
				}
			}
		}
		#end
		return lines.join('\n');
	}

	public static inline function localMonotonicMs():Float
	{
		return #if sys Sys.time() * 1000.0 #else haxe.Timer.stamp() * 1000.0 #end;
	}

	public static inline function hasServerClockSync():Bool
	{
		return _hasServerClockSync;
	}

	public static inline function getServerTimeMs():Float
	{
		return localMonotonicMs() + _serverClockOffsetMs;
	}

	public static function requestClockSyncBurst(count:Int = 3)
	{
		if (!connected) return;
		if (count > _burstPingsRemaining) _burstPingsRemaining = count;
		_burstPingTimer = 0.0;
	}

	public static function parseFloatField(v:Dynamic, fallback:Float = 0.0):Float
	{
		if (v == null) return fallback;
		if (Std.isOfType(v, Float) || Std.isOfType(v, Int)) return cast v;
		var f:Float = Std.parseFloat(Std.string(v));
		return Math.isNaN(f) ? fallback : f;
	}

	static function sendClockPing()
	{
		if (!connected) return;
		var nowMs:Float = localMonotonicMs();
		_pingSentAt = nowMs / 1000.0;
		sendJson({t: 'ping', ts: nowMs, clientTs: nowMs, lastPing: getEffectivePingMs()});
	}

	public static function poll()
	{
		if (!_pollHooked)
		{
			var st = openfl.Lib.current != null ? openfl.Lib.current.stage : null;
			if (st != null)
			{
				_pollHooked = true;
				st.addEventListener(openfl.events.Event.ENTER_FRAME, function(_) { _pollFrameSeq++; }, false, 999);
			}
		}
		if (_pollHooked)
		{
			if (_lastPolledSeq == _pollFrameSeq) return;
			_lastPolledSeq = _pollFrameSeq;
		}
		var _plT0:Float = haxe.Timer.stamp();
		OnlineAvatarManager.poll();
		var _plT1:Float = haxe.Timer.stamp();
		OnlineWtClient.update(FlxG.elapsed);
		var _plT2:Float = haxe.Timer.stamp();
		edgePingMs = OnlineWtClient.rttMs;
		var curSt = flixel.FlxG.state;
		if (curSt != _lastPollStateRef)
		{
			_lastPollStateRef = curSt;
			_lastPollStateIsOnline = (curSt != null) && (Std.isOfType(curSt, online.states.OnlineMenuState)
				|| Std.isOfType(curSt, online.states.OnlineRoomState)
				|| Std.isOfType(curSt, online.states.OnlineResultsState));
		}
		var needsLiveOnlineBg:Bool = (room != null || inMatch || _lastPollStateIsOnline);
		if (needsLiveOnlineBg)
		{
			if (FlxG.autoPause) FlxG.autoPause = false;
			if (FlxG.game != null && FlxG.game.focusLostFramerate < 60)
				FlxG.game.focusLostFramerate = 60;
		}
		else if (FlxG.autoPause != backend.ClientPrefs.data.autoPause)
		{
			FlxG.autoPause = backend.ClientPrefs.data.autoPause;
		}

		var _plT3:Float = haxe.Timer.stamp();
		if (ws != null)
		{
			var modSyncActive:Bool = #if sys OnlineModSync.progress.active #else false #end;
			ws.lowLatencyMode = inMatch || modSyncActive;
			ws.poll();
		}
		var _plT4:Float = haxe.Timer.stamp();

		var queued:Array<{fn:Void->Void, pos:haxe.PosInfos}> = null;
		#if sys
		_mainQueueMutex.acquire();
		if (_mainQueue.length > 0)
		{
			queued = _mainQueue;
			_mainQueue = [];
		}
		_mainQueueMutex.release();
		#else
		if (_mainQueue.length > 0)
		{
			queued = _mainQueue;
			_mainQueue = [];
		}
		#end
		var _qCount:Int = queued != null ? queued.length : 0;
		if (queued != null)
		{
			for (item in queued)
			{
				var _cb0:Float = haxe.Timer.stamp();
				try { item.fn(); } catch (e:Dynamic) { trace('[OnlineManager] Callback error: $e'); }
				var _cbMs:Int = Math.round((haxe.Timer.stamp() - _cb0) * 1000);
				if (_cbMs >= 15)
				{
					var _src:String = item.pos != null ? (item.pos.className + '.' + item.pos.methodName + ':' + item.pos.lineNumber) : '?';
					logFreeze('ONL:QCB', 'dt=' + _cbMs + 'ms src=' + _src);
				}
			}
		}
		var _plT5:Float = haxe.Timer.stamp();
		var _plTotMs:Int = Math.round((_plT5 - _plT0) * 1000);
		if (_plTotMs >= 15)
			logFreeze('ONL:POLL', 'tot=' + _plTotMs + 'ms av=' + Math.round((_plT1 - _plT0) * 1000) + ' wt=' + Math.round((_plT2 - _plT1) * 1000) + ' ws=' + Math.round((_plT4 - _plT3) * 1000) + ' q=' + Math.round((_plT5 - _plT4) * 1000) + ' qn=' + _qCount);

		if (connected)
		{
			var now:Float = #if sys Sys.time() #else haxe.Timer.stamp() #end;
			if (_lastPollTime <= 0) _lastPollTime = now;
			var dt:Float = now - _lastPollTime;
			_lastPollTime = now;
			if (dt < 0 || dt > 5) dt = 0.016;

			if (_burstPingsRemaining > 0)
			{
				_burstPingTimer -= dt;
				if (_burstPingTimer <= 0)
				{
					_burstPingsRemaining--;
					_burstPingTimer = 0.18;
					_pingTimer = 0;
					sendClockPing();
				}
			}
			else
			{
				_pingTimer += dt;
				var pingInterval:Float = (room != null || inMatch) ? 2.5 : 22.0;
				if (_pingTimer >= pingInterval)
				{
					_pingTimer = 0;
					sendClockPing();
				}
			}

			tickSyncWatchdog(now);
			OnlineVoiceChat.update();
		}
		online.competitive.CompetitiveClient.pollMainCallbacks();
		tickHttpPollTransport();
	}

	static function sendHelloPacket(targetUrl:String):Void
	{
		var plat = #if android 'Android' #elseif windows 'Windows' #elseif linux 'Linux' #elseif mac 'macOS' #else 'Desktop' #end;
		var ver = states.MainMenuState.ulisegasVersion;
		var commitShort = (backend.UpdateChecker.BUILD_GIT_HASH != null && backend.UpdateChecker.BUILD_GIT_HASH.length >= 7)
			? backend.UpdateChecker.BUILD_GIT_HASH.substr(0, 7).toLowerCase()
			: '';
		var srcHash = backend.UpdateChecker.ONLINE_INTEGRITY_HASH != null ? backend.UpdateChecker.ONLINE_INTEGRITY_HASH : '';
		var sig = OnlineServerExt.computeClientSig(ver, commitShort, srcHash, plat);
		var authTok:String = !isLanMode ? getSavedAuthToken(targetUrl) : '';
		sendJson({
			t: 'hello',
			protocol: PROTOCOL_VERSION,
			instanceId: getClientInstanceId(),
			name: getNickname(),
			skin: getSkin(),
			allowCharSwap: getAllowCharSwap(),
			muteSingSounds: getMuteOwnSingSounds(),
			platform: plat,
			version: ver,
			commit: commitShort,
			sourceHash: srcHash,
			sig: sig,
			authToken: authTok,
			deviceId: backend.ClientPrefs.getOrCreateDeviceId(),
			bgSync: true,
			dropStreamCap: #if sys true #else false #end,
			canSeed: #if (!mobile && sys) true #else false #end
		});
	}

	static var _httpPollActive:Bool = false;
	static var _httpPollBaseUrl:String = '';
	static var _httpPollCursor:Int = 0;
	static var _httpPollInFlight:Bool = false;
	static var _httpPollTimer:Float = 0.0;
	static var _httpPollSessionId:String = '';
	static var _httpPollEpoch:Int = -1;

	public static function startHttpPollTransport(baseUrl:String, ?targetUrl:String = ''):Void
	{
		if (baseUrl == null || baseUrl.trim().length == 0) return;
		var clean = baseUrl.trim();
		while (clean.endsWith('/')) clean = clean.substr(0, clean.length - 1);
		_httpPollBaseUrl = clean;
		_httpPollActive = true;
		_httpPollInFlight = false;
		_httpPollCursor = 0;
		_httpPollTimer = 0.0;
		_httpPollEpoch = _connectEpoch;
		if (_httpPollSessionId.length == 0)
			_httpPollSessionId = backend.ClientPrefs.getOrCreateDeviceId() + '-' + Std.string(Std.int(Math.random() * 999999));
		if (ws != null)
		{
			ws.onOpen = null;
			ws.onText = null;
			ws.onBinary = null;
			ws.onError = null;
			ws.onClose = null;
			try { ws.close(); } catch (_:Dynamic) {}
			ws = null;
		}
		connected = true;
		connecting = false;
		statusText = 'Handshaking (HTTP)...';
		sendHelloPacket((targetUrl != null && targetUrl.length > 0) ? targetUrl : clean);
		if (onConnectedChanged != null) onConnectedChanged(true);
	}

	public static function stopHttpPollTransport():Void
	{
		_httpPollActive = false;
		_httpPollInFlight = false;
		_httpPollBaseUrl = '';
		_httpPollEpoch = -1;
	}

	static function tickHttpPollTransport():Void
	{
		#if sys
		if (!_httpPollActive || _httpPollInFlight || _httpPollBaseUrl.length == 0) return;
		var now:Float = Sys.time();
		if (now < _httpPollTimer) return;
		_httpPollTimer = now + 0.35;
		_httpPollInFlight = true;
		var pollEpoch = _httpPollEpoch;
		var url = _httpPollBaseUrl + '/api/transport/poll?sid=' + StringTools.urlEncode(_httpPollSessionId) + '&cursor=' + _httpPollCursor;
		sys.thread.Thread.create(function() {
			var res = @:privateAccess online.competitive.CompetitiveClient.httpRequest('GET', url, null, 8.0);
			online.competitive.CompetitiveClient.queueMain(function() {
				if (pollEpoch != _httpPollEpoch) return;
				_httpPollInFlight = false;
				if (!_httpPollActive) return;
				if (res.error.length == 0 && res.status >= 200 && res.status < 300)
				{
					var parsed:Dynamic = try Json.parse(res.body) catch (_:Dynamic) null;
					if (parsed != null)
					{
						if (parsed.cursor != null) _httpPollCursor = Std.int(parsed.cursor);
						if (Std.isOfType(parsed.messages, Array))
						{
							for (m in (cast parsed.messages : Array<Dynamic>))
							{
								if (m != null) handleTextMessage(Json.stringify(m));
							}
						}
					}
				}
			});
		});
		#end
	}

	public static function sendJson(obj:Dynamic):Bool
	{
		var payload = Json.stringify(obj);
		if (_httpPollActive && _httpPollBaseUrl.length > 0)
		{
			#if sys
			var url = _httpPollBaseUrl + '/api/transport/send?sid=' + StringTools.urlEncode(_httpPollSessionId);
			sys.thread.Thread.create(function() {
				@:privateAccess online.competitive.CompetitiveClient.httpRequest('POST', url, payload, 8.0);
			});
			return true;
			#else
			return false;
			#end
		}
		if (ws == null || !ws.isOpen) return false;
		return ws.sendText(payload);
	}

	public static function requestRoomList()
	{
		if (connected) sendJson({t: 'listRooms'});
	}

	public static function createRoom(
		roomName:String,
		isPrivate:Bool = false,
		password:String = '',
		noFail:Bool = true,
		syncMode:String = 'song',
		streamOptimized:Bool = true,
		maxPlayers:Int = 8,
		allowSkins:Bool = true,
		winCondition:String = 'score',
		disableModcharts:Bool = false,
		disableShaders:Bool = false,
		?useLan:Null<Bool> = null,
		shadersPolicy:String = 'on',
		streamOptExtreme:Bool = false,
		fairPlayLock:Bool = false
	)
	{
		var effShadersPolicy:String = normalizeShadersPolicy(shadersPolicy, disableShaders);
		var wantLan:Bool = (useLan != null) ? (useLan == true) : isLanMode;
		if (wantLan)
		{
			hostLanAndCreateRoom(roomName, isPrivate, password, noFail, syncMode, streamOptimized, maxPlayers, allowSkins, winCondition, disableModcharts, effShadersPolicy == 'off', effShadersPolicy, streamOptExtreme, fairPlayLock);
			return;
		}
		if (isLanMode)
		{
			disconnectQuietly(true);
			isLanMode = false;
		}
		var effSyncMode = 'song';
		var effStreamOpt = canCustomizeTransfer() ? streamOptimized : true;
		var effStreamExt = effStreamOpt && streamOptExtreme;
		localStreamOptExtreme = effStreamExt;
		var go = function()
		{
			chatLog = [];
			pendingModPrompt = null;
			matchStrictCache = false;
			sendJson({
				t: 'createRoom',
				roomName: roomName,
				isPrivate: isPrivate,
				password: password,
				noFail: noFail,
				syncMode: effSyncMode,
				transferMode: 'link',
				streamOptimized: effStreamOpt,
				streamOptExtreme: effStreamExt,
				maxPlayers: maxPlayers,
				allowSkins: allowSkins,
				disableModcharts: disableModcharts,
				notesOnly: backend.ClientPrefs.data.notesOnly,
				turnCountdown: backend.ClientPrefs.data.turnCountdown,
				fairPlayLock: fairPlayLock,
				disableShaders: effShadersPolicy == 'off',
				shadersPolicy: effShadersPolicy,
				hostDisableNoteRGB: backend.ClientPrefs.data.disableNoteRGB,
				hostDisableNoteRGBPixel: backend.ClientPrefs.data.disableNoteRGBPixel,
				hostColorlessNotes: backend.ClientPrefs.data.colorlessNotes,
				hostDisableSplashRGB: backend.ClientPrefs.data.disableSplashRGB,
				hostNoteColorScope: backend.ClientPrefs.data.noteColorScope,
				winCondition: winCondition
			});
		};
		if (connected && !isLanMode) go();
		else connectAuto(go);
	}

	public static function joinRoom(roomCode:String, password:String = '')
	{
		var code = roomCode != null ? roomCode.trim().toUpperCase() : '';
		if (code.length == 0)
		{
			if (onErrorMessage != null) onErrorMessage('Enter a Room Code or Local IP first.');
			return;
		}
		if (isLanMode)
		{
			disconnectQuietly(true);
			isLanMode = false;
		}
		var go = function()
		{
			chatLog = [];
			pendingModPrompt = null;
			_lastJoinRequest = {lan: false, target: '', roomId: code, title: code};
			sendJson({t: 'joinRoom', roomId: code, password: password});
		};
		if (connected && !isLanMode) go();
		else connectAuto(go);
	}

	public static function leaveRoom()
	{
		#if sys
		OnlineModSync.cancelAll();
		OnlineP2PTransfer.cancelAll();
		clearCloudDropQueue();
		#end
		clearPeerSkinState();
		pendingModPrompt = null;
		_pendingPassiveMatchData = null;
		_passiveSyncUnavailable = false;
		resetSyncWatchdogState();
		clearLobbyCharOffsets();
		OnlineVoiceChat.shutdown();
		_silentHostTids.clear();
		_guestSeedTids.clear();
		_activeDownloadIsGuestSeed = false;
		_silentP2pRetryCount = 0;
		inMatch = false;
		backend.Mods.onlineModCacheRoot = '';
		backend.Mods.onlineStrictCacheOnly = false; backend.Mods.onlineManifestAllowed = null;
		backend.VSliceModCompat.onlineForceActive = false; backend.CNECompact.onlineForceActive = false;
		restoreMatchShadersOverride();
		FlxG.autoPause = backend.ClientPrefs.data.autoPause;
		if (connected && room != null) sendJson({t: 'leaveRoom'});
		var wasLan:Bool = isLanMode;
		var wasHostLan:Bool = isHostingLanServer;
		room = null;
		chatLog = [];
		currentManifest = [];
		matchPortKeys = 0;
		matchOverchart = 0;
		liveScores.clear();
		if (wasLan)
		{
			#if sys
			if (wasHostLan) Sys.sleep(0.03);
			#end
			disconnectQuietly(true);
			isLanMode = false;
			statusText = 'Disconnected';
		}
	}

	public static var hideCodeIp:Bool = false;
	public static inline final MAX_CHAT_WORDS:Int = 200;
	public static inline final MAX_CHAT_CHARS:Int = 1600;

	public static function limitChatText(raw:String):String
	{
		if (raw == null) return '';
		var clean:String = raw.replace('\r', ' ').replace('\n', ' ').replace('\t', ' ').trim();
		if (clean.length == 0) return '';
		var words:Array<String> = [];
		var cur = new StringBuf();
		for (i in 0...clean.length)
		{
			var ch = clean.charAt(i);
			if (ch == ' ')
			{
				if (cur.length > 0)
				{
					words.push(cur.toString());
					if (words.length >= MAX_CHAT_WORDS) break;
					cur = new StringBuf();
				}
			}
			else
			{
				cur.add(ch);
			}
		}
		if (cur.length > 0 && words.length < MAX_CHAT_WORDS)
			words.push(cur.toString());
		var out = words.join(' ');
		if (out.length > MAX_CHAT_CHARS)
			out = out.substr(0, MAX_CHAT_CHARS).trim();
		return out;
	}

	public static function maskSensitiveChatText(raw:String):String
	{
		if (raw == null || raw.length == 0 || !hideCodeIp) return raw != null ? raw : '';
		var out:String = raw;
		// mask IPv4 addresses (with optional:port)
		var ipRe = ~/\b(?:\d{1,3}\.){3}\d{1,3}(?::\d{1,5})?\b/g;
		out = ipRe.replace(out, '•••.•••.•••.•••');
		// also mask exact LAN share address & active room code when hide IP/Code is enabled
		if (isLanMode)
		{
			var shareAddr = getLanShareAddress();
			if (shareAddr != null && shareAddr.length >= 7 && out.indexOf(shareAddr) >= 0)
				out = out.replace(shareAddr, '•••.•••.•••.•••');
		}
		else if (room != null && room.id != null && room.id.length >= 4)
		{
			if (out.indexOf('#' + room.id) >= 0)
				out = out.replace('#' + room.id, '#••••••');
			if (out.indexOf(room.id) >= 0)
				out = out.replace(room.id, '••••••');
		}
		return out;
	}

	public static function sendChat(text:String)
	{
		var clean = limitChatText(text);
		if (clean.length > 0 && connected && room != null)
			sendJson({t: 'chat', text: clean});
	}

	public static function pushLocalSystemChat(text:String)
	{
		if (text == null || text.trim().length == 0) return;
		var entry:OnlineChatEntry = {
			from: '',
			name: 'System',
			text: text.trim(),
			system: true
		};
		chatLog.push(entry);
		if (chatLog.length > 60) chatLog.shift();
		if (onChatAdded != null) onChatAdded(entry);
		if (onInGameChatAdded != null) onInGameChatAdded(entry);
	}

	static var _swapSidePendingUntil:Float = 0.0;
	static var _swapSideDesiredBf:Bool = true;

	public static function swapSide()
	{
		if (connected && room != null && !inMatch)
		{
			var sm = getRoomSideMode(room);
			if (sm != 'bf' && sm != 'dad')
			{
				var me = getLocalPlayer();
				if (me != null && !me.isSpectator)
				{
					me.bfSide = !me.bfSide;
					if (myId != null && myId.length > 0 && lobbyCharOffsets.exists(myId))
					{
						lobbyCharOffsets.remove(myId);
						sendJson({t: 'lobbyMove', ox: 0, oy: 0});
					}
					_swapSideDesiredBf = me.bfSide;
					_swapSidePendingUntil = haxe.Timer.stamp() + 0.65;
					if (onRoomUpdated != null) onRoomUpdated();
				}
			}
			sendJson({t: 'swapSide'});
		}
	}

	public static function updateRoomSettings(
		?isPrivate:Null<Bool>,
		?noFail:Null<Bool>,
		?syncMode:String,
		?streamOptimized:Null<Bool>,
		?maxPlayers:Null<Int>,
		?allowSkins:Null<Bool>,
		?winCondition:String,
		?disableModcharts:Null<Bool>,
		?disableShaders:Null<Bool>,
		?fairPlayLock:Null<Bool>,
		?shadersPolicy:String,
		?password:String,
		?streamOptExtreme:Null<Bool>,
		?sideMode:String,
		?notesOnly:Null<Bool>,
		?turnCountdown:Null<Bool>,
		?transferMode:String
	)
	{
		if (!connected || room == null || !isHost() || inMatch) return;
		var payload:Dynamic = {
			t: 'updateRoom',
			hostDisableNoteRGB: backend.ClientPrefs.data.disableNoteRGB,
			hostDisableNoteRGBPixel: backend.ClientPrefs.data.disableNoteRGBPixel,
			hostColorlessNotes: backend.ClientPrefs.data.colorlessNotes,
			hostDisableSplashRGB: backend.ClientPrefs.data.disableSplashRGB,
			hostNoteColorScope: backend.ClientPrefs.data.noteColorScope
		};
		if (isSongProvider())
			payload.overchart = backend.OverchartUtil.getConfiguredLevel();
		if (isPrivate != null) payload.isPrivate = isPrivate;
		if (noFail != null) payload.noFail = noFail;
		if (syncMode != null && canCustomizeTransfer())
		{
			payload.syncMode = 'song';
			room.syncMode = 'song';
		}
		if (streamOptimized != null && canCustomizeTransfer())
		{
			payload.streamOptimized = streamOptimized;
			room.streamOptimized = streamOptimized;
		}
		if (streamOptExtreme != null)
		{
			var nextOpt:Bool = (streamOptimized != null && canCustomizeTransfer()) ? streamOptimized : (room.streamOptimized == true);
			var effExt = nextOpt && (streamOptExtreme == true);
			localStreamOptExtreme = effExt;
			room.streamOptExtreme = effExt;
			payload.streamOptExtreme = effExt;
		}
		else if (streamOptimized == false && canCustomizeTransfer())
		{
			localStreamOptExtreme = false;
			room.streamOptExtreme = false;
			payload.streamOptExtreme = false;
		}
		if (maxPlayers != null) payload.maxPlayers = maxPlayers;
		if (allowSkins != null) payload.allowSkins = allowSkins;
		if (winCondition != null) payload.winCondition = winCondition;
		if (disableModcharts != null) payload.disableModcharts = disableModcharts;
		if (shadersPolicy != null)
		{
			var normPol:String = normalizeShadersPolicy(shadersPolicy, disableShaders);
			payload.shadersPolicy = normPol;
			payload.disableShaders = (normPol == 'off');
		}
		else if (disableShaders != null)
		{
			payload.disableShaders = disableShaders;
			payload.shadersPolicy = disableShaders ? 'off' : 'on';
		}
		if (fairPlayLock != null) payload.fairPlayLock = fairPlayLock;
		if (sideMode != null) payload.sideMode = (sideMode == 'bf' || sideMode == 'dad') ? sideMode : 'auto';
		if (notesOnly != null) payload.notesOnly = notesOnly;
		if (turnCountdown != null) payload.turnCountdown = turnCountdown;
		if (transferMode != null)
		{
			var tm = (transferMode == 'direct') ? 'direct' : 'link';
			payload.transferMode = tm;
			room.transferMode = tm;
		}
		if (password != null) payload.password = password;
		sendJson(payload);
	}

	public static function setSongSelector(targetPlayerId:String)
	{
		if (!connected || room == null || !isHost() || inMatch) return;
		sendJson({t: 'setSongSelector', targetId: targetPlayerId != null ? targetPlayerId : ''});
	}

	public static function transferHost(targetPlayerId:String)
	{
		if (isLanMode) return;
		if (!connected || room == null || !isHost() || inMatch) return;
		if (targetPlayerId == null || targetPlayerId.length == 0 || targetPlayerId == myId) return;
		sendJson({t: 'transferHost', targetId: targetPlayerId});
	}

	public static function kickPlayer(targetPlayerId:String, ?reason:String = '')
	{
		if (!connected || room == null || !isHost() || inMatch) return;
		if (targetPlayerId == null || targetPlayerId.length == 0 || targetPlayerId == myId) return;
		sendJson({t: 'kickPlayer', targetId: targetPlayerId, reason: reason != null ? reason : ''});
	}

	public static function banPlayer(targetPlayerId:String, ?reason:String = '')
	{
		if (!connected || room == null || !isHost() || inMatch) return;
		if (targetPlayerId == null || targetPlayerId.length == 0 || targetPlayerId == myId) return;
		sendJson({t: 'banPlayer', targetId: targetPlayerId, reason: reason != null ? reason : ''});
	}

	public static function setLobbyReady(ready:Bool)
	{
		if (!connected || room == null || inMatch) return;
		var me = getLocalPlayer();
		if (me != null && !me.isSpectator)
			me.lobbyReady = ready;
		#if sys
		if (ready && isSongProvider() && !room.isBaseSong && room.streamOptimized && room.modFolder != null && room.modFolder.length > 0 && currentManifest.length > 0 && OnlineModSync.hasPermanentMod(room.modFolder))
		{
			if (onRoomUpdated != null) onRoomUpdated();
			OnlineModSync.ensureHostOptimizedMirrorAsync(room.modFolder, currentManifest, function(_)
			{
				if (connected && room != null && !inMatch)
				{
					var curMe = getLocalPlayer();
					if (curMe != null && !curMe.isSpectator && curMe.lobbyReady == true)
						sendJson({t: 'setLobbyReady', ready: true});
				}
			}, isStreamOptExtreme());
			return;
		}
		#end
		sendJson({t: 'setLobbyReady', ready: ready});
		if (onRoomUpdated != null) onRoomUpdated();
	}

	public static function isLocalLobbyReady():Bool
	{
		var me = getLocalPlayer();
		if (me == null) return false;
		return me.lobbyReady == true;
	}

	public static function areAllNonHostPlayersLobbyReady():Bool
	{
		if (room == null || room.members == null) return false;
		var count = 0;
		for (m in room.members)
		{
			if (m == null || m.isSpectator) continue;
			count++;
			if (m.lobbyReady != true) return false;
		}
		return count > 0;
	}

	public static function sendLobbyPose(dir:Int, hold:Bool = false, miss:Bool = false)
	{
		if (!connected || room == null || inMatch) return;
		if (dir < -1 || dir > 3) return;
		sendJson({t: 'lobbyPose', dir: dir, hold: hold, miss: miss});
	}

	public static function sendLobbyEmote(animName:String)
	{
		if (!connected || room == null) return;
		if (animName == null) return;
		var clean = animName.trim().substr(0, 48);
		if (clean.length == 0) return;
		sendJson({t: 'lobbyEmote', anim: clean});
	}

	public static var lobbyCharOffsets:Map<String, {ox:Float, oy:Float}> = new Map();

	public static function getLobbyCharOffset(playerId:String):{ox:Float, oy:Float}
	{
		if (playerId != null && lobbyCharOffsets.exists(playerId))
		{
			var v = lobbyCharOffsets.get(playerId);
			if (v != null) return v;
		}
		return {ox: 0.0, oy: 0.0};
	}

	public static function clearLobbyCharOffsets()
	{
		lobbyCharOffsets.clear();
	}

	public static function sendLobbyMove(ox:Float, oy:Float)
	{
		if (!connected || room == null || inMatch) return;
		var cx = Std.int(Math.max(-420, Math.min(420, Math.round(ox))));
		var cy = Std.int(Math.max(-240, Math.min(240, Math.round(oy))));
		if (myId != null && myId.length > 0)
			lobbyCharOffsets.set(myId, {ox: cx, oy: cy});
		sendJson({t: 'lobbyMove', ox: cx, oy: cy});
	}

	static inline final MAX_P2P_RETRIES:Int = 6;
	static inline final MAX_P2P_NO_REPLY_RETRIES:Int = 2;
	static var _p2pRetryCount:Int = 0;
	static var _p2pBlockedRetryCount:Int = 0;
	static var _p2pEverConnectedKey:String = '';
	static var _p2pRetryEpoch:Int = 0;
	static var _p2pRetryKey:String = '';
	static var _p2pMirrorFallbackKey:String = '';
	static var _silentHostTids:Map<String, Bool> = new Map();
	static var _guestSeedTids:Map<String, Bool> = new Map();
	static var _activeDownloadIsGuestSeed:Bool = false;
	static var _silentP2pRetryCount:Int = 0;
	static var _silentP2pRetryKey:String = '';
	static var _pendingPassiveMatchData:Dynamic = null;
	static var _pendingPassiveMatchAt:Float = 0.0;
	static var _passiveSyncUnavailable:Bool = false;
	static var _guestRetryAttempts:Int = 0;
	static var _guestRetryEpoch:Int = 0;
	static var _lastGuestDiffMeta:{modFolder:String, songPath:String, isTemp:Bool, streamOpt:Bool, streamExt:Bool} = null;
	static var _manifestEpoch:Int = 0;
	static var _diffInFlight:Bool = false;
	static var _syncStuckSince:Float = 0.0;
	static var _syncWatchSongKey:String = '';
	static var _autoResyncAttempts:Int = 0;
	static var _lastResyncSentAt:Float = 0.0;
	static var _syncRetryUiNotified:Bool = false;
	static var _syncFailureNotice:String = '';
	public static var onSyncNotice:String->Void = null;

	static function resetSyncWatchdogState()
	{
		_manifestEpoch++;
		_diffInFlight = false;
		_syncStuckSince = 0.0;
		_syncWatchSongKey = '';
		_autoResyncAttempts = 0;
		_syncRetryUiNotified = false;
		_syncFailureNotice = '';
	}

	static inline function getSyncClockNow():Float
	{
		return #if sys Sys.time() #else haxe.Timer.stamp() #end;
	}

	static function buildSyncSongKey(r:OnlineRoomData):String
	{
		if (r == null) return '';
		return '${r.song}::${r.diff}::${r.modFolder}::${r.syncMode}::${r.streamOptimized ? 1 : 0}::${r.songProviderId}';
	}

	public static function getSyncFailureNotice():String
	{
		return _syncFailureNotice;
	}

	public static function getSyncRetryCooldownLeft():Float
	{
		var rem = 2.5 - (getSyncClockNow() - _lastResyncSentAt);
		return rem > 0.0 ? rem : 0.0;
	}

	public static function canRetrySync():Bool
	{
		if (!connected || room == null || inMatch || isSongProvider() || isPassiveSpectator())
			return false;
		if (room.song == null || room.song.trim().length == 0)
			return false;
		if (pendingModPrompt != null)
			return false;
		#if sys
		if (OnlineModSync.getProgressSnapshot().active)
			return false;
		#end
		var me = getLocalPlayer();
		if (me == null || me.modState == 'ready')
			return false;
		if (me.modState == 'error' || me.modState == 'declined' || me.modState == 'missing_base')
			return true;
		if (!_diffInFlight && _syncStuckSince > 0.0)
		{
			var elapsed:Float = getSyncClockNow() - _syncStuckSince;
			if (me.modState == 'checking' && elapsed >= 5.5) return true;
			if (me.modState == 'downloading' && elapsed >= 7.0) return true;
		}
		return false;
	}

	public static function requestSongResync(isAuto:Bool = false):Bool
	{
		if (!connected || room == null || inMatch || isSongProvider() || isPassiveSpectator())
			return false;
		if (room.song == null || room.song.trim().length == 0)
			return false;
		var now:Float = getSyncClockNow();
		if ((now - _lastResyncSentAt) < 2.5)
			return false;

		_lastResyncSentAt = now;
		_syncStuckSince = now;
		_syncFailureNotice = '';
		if (!isAuto)
		{
			_autoResyncAttempts = 0;
			_syncRetryUiNotified = false;
			#if sys
			_guestRetryAttempts = 0;
			#end
		}
		var myEpoch:Int = ++_manifestEpoch;
		_diffInFlight = false;
		pendingModPrompt = null;

		#if sys
		_p2pRetryCount = 0;
		_p2pRetryEpoch++;
		_guestRetryEpoch++;
		OnlineModSync.cancelAll();
		OnlineP2PTransfer.cancelAll();
		clearCloudDropQueue();
		OnlineModSync.addTransferLog(isAuto ? '[Sync] Auto-resync requested (stalled in checking/sync).' : '[Sync] Manual resync requested by user.');
		#end

		sendJson({t: 'resyncSong'});

		if (onSyncNotice != null)
		{
			onSyncNotice(isAuto
				? backend.Language.getPhrase('online_sync_auto_retry', 'Sync stalled - retrying automatically...')
				: backend.Language.getPhrase('online_sync_retrying', 'Retrying song sync...'));
		}

		// backward-compat fallback: if connected to an older server that doesn't handle resyncSong
		// re-run diffManifestAsync locally on our cached manifest after 2.8s if no fresh songManifest arrived
		#if sys
		if (_lastGuestDiffMeta != null && currentManifest != null && currentManifest.length > 0)
		{
			var meta = _lastGuestDiffMeta;
			var snapManifest = currentManifest.copy();
			sys.thread.Thread.create(function()
			{
				Sys.sleep(2.8);
				runOnMain(function()
				{
					if (myEpoch != _manifestEpoch || !connected || room == null || isSongProvider()) return;
					if (OnlineModSync.getProgressSnapshot().active || _diffInFlight) return;
					_diffInFlight = true;
					OnlineModSync.diffManifestAsync(meta.modFolder, meta.songPath, snapManifest, meta.isTemp, meta.streamOpt, function(diffRes)
					{
						if (myEpoch != _manifestEpoch) return;
						_diffInFlight = false;
						if (!connected || room == null || isSongProvider()) return;
						try
						{
							if (diffRes.missing.length == 0)
							{
								if (!meta.isTemp) OnlineModSync.ensureModRegisteredAndEnabled(meta.modFolder);
								sendJson({t: 'modStatus', state: 'ready', percent: 100, missingFiles: 0, missingBytes: 0});
								if (onSongPreviewReady != null) onSongPreviewReady();
								if (onRoomUpdated != null) onRoomUpdated();
								return;
							}
							var totalManB = 0.0;
							for (meEntry in snapManifest) if (meEntry != null && meEntry.s > 0) totalManB += meEntry.s;
							var resumePct:Int = (totalManB > 0) ? Std.int(Math.min(99, Math.round(((totalManB - diffRes.missingBytes) / totalManB) * 100))) : 0;
							_lastRequestedIndices = diffRes.missing.copy();
							_lastRequestedBytes = diffRes.missingBytes;
							_lastRequestedIsTemp = meta.isTemp;
							_lastRequestedIsOpt = meta.streamOpt;
							sendJson({
								t: 'modStatus',
								state: 'downloading',
								percent: resumePct,
								missingFiles: diffRes.missing.length,
								missingBytes: diffRes.missingBytes
							});
							sendJson({t: 'modRequest', files: diffRes.missing, dropReuse: true});
							if (onRoomUpdated != null) onRoomUpdated();
						}
						catch (e:Dynamic)
						{
							_syncFailureNotice = Std.string(e);
							sendJson({t: 'modStatus', state: 'error', percent: 0});
							if (onRoomUpdated != null) onRoomUpdated();
						}
					}, meta.streamExt, currentMatchMirrorUrl);
				});
			});
		}
		#end

		if (onModPromptChanged != null) onModPromptChanged();
		if (onRoomUpdated != null) onRoomUpdated();
		return true;
	}

	static function tickSyncWatchdog(now:Float)
	{
		if (!connected || room == null || inMatch || isSongProvider() || isPassiveSpectator())
		{
			_syncStuckSince = 0.0;
			_syncRetryUiNotified = false;
			return;
		}
		if (room.song == null || room.song.trim().length == 0)
		{
			_syncWatchSongKey = '';
			_syncStuckSince = 0.0;
			_autoResyncAttempts = 0;
			_syncRetryUiNotified = false;
			_syncFailureNotice = '';
			return;
		}

		var skey:String = buildSyncSongKey(room);
		if (skey != _syncWatchSongKey)
		{
			_syncWatchSongKey = skey;
			_syncStuckSince = 0.0;
			_autoResyncAttempts = 0;
			_syncRetryUiNotified = false;
			_syncFailureNotice = '';
		}

		var me = getLocalPlayer();
		if (me == null) return;
		var progActive:Bool = #if sys OnlineModSync.getProgressSnapshot().active #else false #end;
		var cloudGraceActive:Bool = #if sys ((now < _cloudDropWatchdogGraceUntil) || hasActiveCloudDropDownloads()) #else false #end;
		if (me.modState == 'ready' || progActive || cloudGraceActive || _diffInFlight || pendingModPrompt != null)
		{
			_syncStuckSince = 0.0;
			_syncRetryUiNotified = false;
			if (me.modState == 'ready')
			{
				_autoResyncAttempts = 0;
				_syncFailureNotice = '';
			}
			return;
		}

		if (me.modState == 'checking' || me.modState == 'downloading')
		{
			if (_syncStuckSince <= 0.0) _syncStuckSince = now;
			var elapsed:Float = now - _syncStuckSince;

			// auto-recover before bothering the user (up to 2 automatic retries)
			var autoDelay:Float = (me.modState == 'checking')
				? (_autoResyncAttempts == 0 ? 4.0 : 9.5)
				: (_autoResyncAttempts == 0 ? 7.0 : 14.0);
			if (_autoResyncAttempts < 2 && elapsed >= autoDelay && (now - _lastResyncSentAt) >= 3.0)
			{
				_autoResyncAttempts++;
				requestSongResync(true);
				return;
			}

			// surface the native retry sync button once threshold is crossed
			var uiThreshold:Float = (me.modState == 'checking') ? 5.5 : 7.0;
			if (!_syncRetryUiNotified && elapsed >= uiThreshold)
			{
				_syncRetryUiNotified = true;
				if (onRoomUpdated != null) onRoomUpdated();
			}
		}
	}

	static function tryLaunchPendingPassiveMatch()
	{
		if (_pendingPassiveMatchData == null) return;
		if (!connected || room == null || !room.inGame || !isPassiveSpectator())
		{
			_pendingPassiveMatchData = null;
			return;
		}
		if (inMatch) return;
		var payload:Dynamic = _pendingPassiveMatchData;
		_pendingPassiveMatchData = null;
		#if sys
		var extraMs = Std.int(Math.max(0, Math.round((Sys.time() - _pendingPassiveMatchAt) * 1000.0)));
		var baseElapsed:Int = (payload.lateJoinElapsedMs != null) ? Std.int(Math.max(0, Std.int(payload.lateJoinElapsedMs))) : 0;
		payload.lateJoinElapsedMs = baseElapsed + extraMs;
		#end
		if (onEnterPlayState != null) onEnterPlayState(payload);
		else launchPlayStateFromMatch(payload);
	}

	static function handleHostP2PFailure(
		tid:String,
		modF:String,
		files:Array<Int>,
		streamOpt:Bool,
		streamExt:Bool,
		reasonDiag:String,
		silent:Bool = false
	)
	{
		if (!connected || room == null) return;
		var curKey:String = room.id + '|' + modF + '|' + (room.songPath != null ? room.songPath : '');
		if (silent)
		{
			if (_silentP2pRetryKey != curKey)
			{
				_silentP2pRetryKey = curKey;
				_silentP2pRetryCount = 0;
			}
			_silentP2pRetryCount++;
			if (_silentP2pRetryCount <= 2)
			{
				_silentHostTids.remove(tid);
				sendJson({t: 'modCancel', transferId: tid, reason: 'p2p_retry'});
			}
			else
			{
				startHostCloudDropFallback(tid, modF, currentManifest.copy(), files.copy(), streamOpt, streamExt, true);
			}
			return;
		}
		if (_p2pRetryKey != curKey)
		{
			_p2pRetryKey = curKey;
			_p2pRetryCount = 0;
			_p2pBlockedRetryCount = 0;
		}
		// distinguish strict zero-UDP-reply (CGNAT/firewall) from post-connect stalls so a peer whose UDP link
		// already worked never gets prematurely cut off at 2 attempts by a transient post-stall punch miss
		var isZeroUdpReply:Bool = (reasonDiag != null && (reasonDiag.indexOf('no_udp_reply') >= 0 || reasonDiag.indexOf('rx=0') >= 0));
		var provenUdpPeer = (_p2pEverConnectedKey == curKey);
		var hasDirectLinkFallback:Bool = (currentMatchMirrorUrl != null && currentMatchMirrorUrl.length > 0 && online.mods.GameBananaClient.sanitizeMirrorUrl(currentMatchMirrorUrl).length > 0 && _p2pMirrorFallbackKey != curKey);
		var attempt:Int;
		var maxRetriesForReason:Int;
		if (isZeroUdpReply && !provenUdpPeer)
		{
			_p2pBlockedRetryCount++;
			attempt = _p2pBlockedRetryCount;
			maxRetriesForReason = MAX_P2P_NO_REPLY_RETRIES;
		}
		else
		{
			_p2pRetryCount++;
			attempt = _p2pRetryCount;
			maxRetriesForReason = MAX_P2P_RETRIES;
		}
		if (attempt <= maxRetriesForReason)
		{
			OnlineModSync.addTransferLog('P2P fallo intento $attempt/$maxRetriesForReason ($reasonDiag) — reintentando P2P rapido sin perder progreso', true);
			if (attempt == 1 || attempt == maxRetriesForReason)
				pushLocalSystemChat('Retrying transfer ($attempt/$maxRetriesForReason) — resuming...');
			sendJson({t: 'modCancel', transferId: tid, reason: 'p2p_retry'});
		}
		else if (hasDirectLinkFallback)
		{
			_p2pMirrorFallbackKey = curKey;
			OnlineModSync.addTransferLog('P2P agoto $maxRetriesForReason/$maxRetriesForReason intentos ($reasonDiag) -> Fallback a link del mod', true);
			pushLocalSystemChat('Direct transfer failed ($maxRetriesForReason/$maxRetriesForReason) — switching to mod link...');
			sendJson({t: 'modCancel', transferId: tid, reason: 'p2p_link_fallback'});
		}
		else
		{
			OnlineModSync.addTransferLog('P2P agoto $maxRetriesForReason intentos ($reasonDiag) -> Ultimo recurso Cloud Drop', true);
			_usedCloudDropThisSession = true;
			recordNetMetric('p2p_fallback_cloud', {
				role: 'host',
				mod: modF,
				song: room != null ? room.song : '',
				diag: reasonDiag
			});
			recordTransferDiag('transfer_host', 'Host P2P exhausted ($maxRetriesForReason tries): $reasonDiag',
				'role=host | tid=$tid | mod=$modF | lan=$isLanMode | attempts=$maxRetriesForReason | provenUdp=$provenUdpPeer | diag=$reasonDiag');
			pushLocalSystemChat('Direct transfer timed out — switching to backup link...');
			startHostCloudDropFallback(tid, modF, currentManifest.copy(), files.copy(), streamOpt, streamExt, false);
		}
		if (onRoomUpdated != null) onRoomUpdated();
	}

	static function clampManifestToServerLimits(raw:Array<ModManifestEntry>):Array<ModManifestEntry>
	{
		if (raw == null || raw.length == 0) return [];
		var maxSingle:Int = isLanMode ? OnlineModSync.MAX_SINGLE_FILE_BYTES : _serverMaxSingleFileBytes;
		var maxTotal:Float = isLanMode ? (OnlineModSync.MAX_MANIFEST_TOTAL_BYTES : Float) : _serverMaxManifestBytes;
		var out:Array<ModManifestEntry> = [];
		var sum = 0.0;
		for (e in raw)
		{
			if (out.length >= OnlineModSync.MAX_MANIFEST_FILES) break;
			if (e == null || !OnlineModSync.isSafeRelativePath(e.p)) continue;
			var sz:Int = e.s < 0 ? 0 : e.s;
			if (sz > maxSingle) continue;
			if (sum + sz > maxTotal) continue;
			out.push(e);
			sum += sz;
		}
		return out;
	}

	static var _selectSongEpoch:Int = 0;

	public static function resolveRoomVoiceTrack(?r:OnlineRoomData, ?data:Dynamic):String
	{
		var resolvedVt = '';
		if (data != null && data.voiceTrack != null && Std.string(data.voiceTrack).trim().length > 0)
			resolvedVt = Std.string(data.voiceTrack).trim().toLowerCase();
		else if (r != null && r.voiceTrack != null && r.voiceTrack.trim().length > 0)
			resolvedVt = r.voiceTrack.trim().toLowerCase();
		else
		{
			var mtRaw:String = (data != null && data.modTitle != null) ? Std.string(data.modTitle) : ((r != null && r.modTitle != null) ? r.modTitle : '');
			var tagRe = ~/\[([A-Za-z0-9_-]{2,20})\]\s*$/;
			if (mtRaw != null && tagRe.match(mtRaw.trim()))
				resolvedVt = tagRe.matched(1).toLowerCase();
		}
		if (resolvedVt == 'default' || resolvedVt == 'bf') resolvedVt = '';
		return resolvedVt;
	}

	static function hasNativePsychChartInRoot(rootDir:String, songSlug:String, diff:String, ?voiceTrack:String = ''):Bool
	{
		#if sys
		if (rootDir == null || rootDir.length == 0 || songSlug == null || songSlug.length == 0) return false;
		var cleanVt:String = (voiceTrack != null) ? voiceTrack.trim().toLowerCase() : '';
		if (cleanVt.length > 0 && cleanVt != 'default') return false;
		var base:String = rootDir.replace('\\', '/');
		while (base.endsWith('/')) base = base.substr(0, base.length - 1);
		var psSlug:String = backend.Paths.formatToSongPath(songSlug);
		var diffSlug:String = (diff != null && diff.trim().length > 0) ? backend.Paths.formatToSongPath(diff) : '';
		var wantA:String = (diffSlug.length > 0 && diffSlug != 'normal' && diffSlug != 'default')
			? '$psSlug-$diffSlug.json'
			: '$psSlug.json';
		var wantB:String = (diffSlug.length > 0) ? '$psSlug-$diffSlug.json' : wantA;
		var dir:String = '$base/data/$psSlug';
		if (sys.FileSystem.exists(dir + '/' + wantA) && !sys.FileSystem.isDirectory(dir + '/' + wantA)) return true;
		if (wantB != wantA && sys.FileSystem.exists(dir + '/' + wantB) && !sys.FileSystem.isDirectory(dir + '/' + wantB)) return true;
		if (sys.FileSystem.exists(dir) && sys.FileSystem.isDirectory(dir))
		{
			try
			{
				for (f in sys.FileSystem.readDirectory(dir))
				{
					var fl:String = f.toLowerCase();
					if (fl == wantA || fl == wantB) return true;
				}
			}
			catch (_:Dynamic) {}
		}
		#end
		return false;
	}

	public static function selectSong(
		song:String,
		songPath:String,
		diff:String,
		diffList:Array<String>,
		modFolder:String,
		modTitle:String,
		weekName:String,
		?syncModeOverride:String = null,
		?streamOptOverride:Null<Bool> = null,
		?isCodenameSong:Null<Bool> = null,
		?streamOptExtremeOverride:Null<Bool> = null,
		?voiceTrackOverride:String = null,
		isSkinRefresh:Bool = false
	)
	{
		if (!connected || room == null || !canSelectSong() || inMatch) return;
		var mySelEpoch:Int = ++_selectSongEpoch;
		#if sys
		if (!isSkinRefresh)
		{
			// immediately stop any active host upload / stale Full-Mod transfer when changing songs/modes
			OnlineModSync.cancelAll();
			OnlineP2PTransfer.cancelAll();
			clearCloudDropQueue();
		}
		#end
		var isBase:Bool = (modFolder == null || modFolder.trim().length == 0);
		var vt:String = (voiceTrackOverride != null)
			? voiceTrackOverride.trim().toLowerCase()
			: ((room.voiceTrack != null) ? room.voiceTrack.trim().toLowerCase() : '');
		if (vt == 'default') vt = '';
		var mode:String = 'song';
		var streamOpt:Bool = (streamOptOverride != null) ? streamOptOverride : (room.streamOptimized == true);
		var streamExt:Bool = streamOpt && ((streamOptExtremeOverride != null) ? (streamOptExtremeOverride == true) : isStreamOptExtreme());
		localStreamOptExtreme = streamExt;
		var isCne:Bool = (isCodenameSong != null) ? (isCodenameSong == true)
			: (!isBase && ((weekName != null && weekName.startsWith('cne_')) || backend.CNECompact.isCodenameModFolder(modFolder)));
		var vsProbeRoot:String = #if sys OnlineModSync.resolveHostSourceRoot(modFolder) #else '' #end;
		var isVs:Bool = #if sys (!isBase && !isCne && backend.VSliceModCompat.isVSliceDiskDir(vsProbeRoot)
			&& !hasNativePsychChartInRoot(vsProbeRoot, songPath, diff, vt)
			&& !hasNativePsychChartInRoot(vsProbeRoot, song, diff, vt)) #else false #end;
		var portKeysVal:Int = backend.ManiaUtil.getConfiguredPortKeys();
		var overchartVal:Int = backend.OverchartUtil.getConfiguredLevel();

		if (isBase)
		{
			isSelectingSong = true;
			statusText = 'Scanning base song...';
			if (onRoomUpdated != null) onRoomUpdated();

			var baseOverlayMod = '';
			#if (sys && MODS_ALLOWED)
			if (vt.length > 0)
			{
				baseOverlayMod = backend.VSliceModCompat.resolveVoiceTrackOverlayMod('', song, vt);
				if (baseOverlayMod.length == 0 && songPath != null && songPath != song)
					baseOverlayMod = backend.VSliceModCompat.resolveVoiceTrackOverlayMod('', songPath, vt);
			}
			#end

			#if sys
			OnlineModSync.buildBaseSongManifestAsync(songPath, weekName, function(manifest:Array<ModManifestEntry>, totalBytes:Int)
			{
				if (mySelEpoch != _selectSongEpoch || !connected || room == null) return;
				manifest = clampManifestToServerLimits(manifest);
				currentManifest = manifest;
				matchStrictCache = false;
				statusText = 'Connected';
				var baseTitle:String = (vt.length > 0) ? ('Base Game ($song) [' + vt.toUpperCase() + ']') : 'Base Game ($song)';
				sendJson({
					t: 'selectSong',
					song: song,
					songPath: songPath,
					diff: diff,
					diffList: diffList,
					modFolder: OnlineModSync.BASE_ONLINE_MOD_FOLDER,
					modTitle: baseTitle,
					weekName: weekName,
					isBaseSong: true,
					voiceTrack: vt,
					portKeys: portKeysVal,
					overchart: overchartVal,
					syncMode: mode,
					streamOptimized: false,
					isSkinRefresh: isSkinRefresh,
					manifest: manifest
				});
				if (room != null)
				{
					room.song = song;
					room.songPath = songPath;
					room.diff = diff;
					room.diffList = diffList;
					room.modFolder = OnlineModSync.BASE_ONLINE_MOD_FOLDER;
					room.modTitle = baseTitle;
					room.weekName = weekName;
					room.isBaseSong = true;
					room.voiceTrack = vt;
					room.portKeys = portKeysVal;
					room.overchart = overchartVal;
					room.isCodename = false;
					room.songProviderId = myId;
					room.syncMode = mode;
					room.streamOptimized = false;
				}
				backend.VSliceModCompat.activeVoiceTrack = vt;
				backend.VSliceModCompat.activeVoiceTrackOverlayMod = baseOverlayMod;
				if (onSongPreviewReady != null) onSongPreviewReady();
			}, diff, vt, baseOverlayMod);
			#else
			isSelectingSong = false;
			currentManifest = [];
			sendJson({
				t: 'selectSong',
				song: song,
				songPath: songPath,
				diff: diff,
				diffList: diffList,
				modFolder: '',
				modTitle: 'Base Game',
				weekName: weekName,
				isBaseSong: true,
				portKeys: portKeysVal,
					overchart: overchartVal,
				syncMode: mode,
				streamOptimized: false,
				isSkinRefresh: isSkinRefresh,
				manifest: []
			});
			if (onSongPreviewReady != null) onSongPreviewReady();
			#end
			return;
		}

		isSelectingSong = true;
		statusText = 'Scanning mod files...';
		// optimistically update local room song fields immediately so the host/Song picker sees the new stage
		// and song characters right away without waiting for manifest hashing, server echo, or guest downloads
		if (room != null)
		{
			room.song = song;
			room.songPath = songPath;
			room.diff = diff;
			room.diffList = diffList;
			room.modFolder = modFolder;
			room.modTitle = modTitle;
			room.weekName = weekName;
			room.isBaseSong = false;
			room.voiceTrack = vt;
			room.portKeys = portKeysVal;
			room.overchart = overchartVal;
			room.isCodename = isCne;
			room.songProviderId = myId;
			room.syncMode = mode;
			room.streamOptimized = streamOpt;
			room.streamOptExtreme = streamExt;
		}
		if (onRoomUpdated != null) onRoomUpdated();
		if (onSongPreviewReady != null) onSongPreviewReady();

		#if sys
		var _selT0:Float = haxe.Timer.stamp();
		OnlineModSync.buildManifestAsync(modFolder, songPath, diff, weekName, mode, function(manifest:Array<ModManifestEntry>, totalBytes:Int)
		{
			if (mySelEpoch != _selectSongEpoch || !connected || room == null) return;
			var _manMs:Int = Math.round((haxe.Timer.stamp() - _selT0) * 1000);
			var _rawTotalBytes:Float = 0.0;
			if (manifest != null) for (_me in manifest) if (_me != null && _me.s > 0) _rawTotalBytes += _me.s;
			if (_rawTotalBytes > (OnlineModSync.MAX_MANIFEST_TOTAL_BYTES : Float))
			{
				isSelectingSong = false;
				statusText = 'Connected';
				var _gbUrl = online.mods.GameBananaClient.getLocalAnyModUrl(modFolder);
				var _errBig = 'This song/mod exceeds the 1 GB online transfer limit (' + OnlineModSync.formatBytes(_rawTotalBytes) + ').\n'
					+ (_gbUrl.length > 0 ? ('Please download it directly from: ' + _gbUrl) : 'Please download it directly from GameBanana or another mirror.');
				reportDetailedError('Mod Too Large (> 1 GB)', _errBig);
				if (onRoomUpdated != null) onRoomUpdated();
				return;
			}
			manifest = clampManifestToServerLimits(manifest);
			statusText = 'Connected';
			if (manifest == null || manifest.length == 0)
			{
				isSelectingSong = false;
				var errTxt = 'No readable files found in mod "$modFolder" for song "$song" [$diff].\nVerify that the mod folder exists inside mods/ and contains valid song/chart files.';
				reportDetailedError('Mod Scan Failed ("$modFolder")', errTxt);
				if (onRoomUpdated != null) onRoomUpdated();
				return;
			}
			currentManifest = manifest;
			matchStrictCache = false;
			var manSnap = manifest.copy();
			var modsDirSnap = mobile.StorageUtil.getModsDirectory();
			var songSlugSnap = backend.Paths.formatToSongPath(songPath.length > 0 ? songPath : song);
			sys.thread.Thread.create(function()
			{
				var _prepT0:Float = haxe.Timer.stamp();
				var mc = OnlineModSync.detectSongModchart(modFolder, manSnap);
				var mirrorUrl = online.mods.GameBananaClient.getLocalAnyModUrl(modFolder);
				var mirrorDlUrl = online.mods.GameBananaClient.getLocalModDlUrl(modFolder);
				var chartHash = '';
				try
				{
					var chartCandidates = [
						modsDirSnap + modFolder + '/data/' + songSlugSnap + '/' + songSlugSnap + '-' + diff.toLowerCase() + '.json',
						modsDirSnap + modFolder + '/data/' + songSlugSnap + '/' + songSlugSnap + '.json'
					];
					for (cand in chartCandidates)
					{
						if (sys.FileSystem.exists(cand))
						{
							chartHash = online.competitive.ChartHasher.computeChartFileHash(cand, portKeysVal);
							if (chartHash.length > 0) break;
						}
					}
				}
				catch (_:Dynamic) {}
				var _prepMs:Int = Math.round((haxe.Timer.stamp() - _prepT0) * 1000);
				runOnMain(function()
				{
					if (mySelEpoch != _selectSongEpoch || !connected || room == null) return;
					currentMatchMirrorUrl = mirrorUrl;
					backend.DebugTrace.code('ONL:SELECT_SONG', 'mod=' + modFolder + ' song=' + song + ' files=' + manSnap.length + ' bytes=' + totalBytes + ' manMs=' + _manMs + ' prepMs=' + _prepMs);
					sendJson({
						t: 'selectSong',
						song: song,
						songPath: songPath,
						diff: diff,
						diffList: diffList,
						modFolder: modFolder,
						modTitle: modTitle,
						weekName: weekName,
						isBaseSong: false,
						voiceTrack: vt,
						isCodename: isCne,
						isVSlice: isVs,
						portKeys: portKeysVal,
						overchart: overchartVal,
						syncMode: mode,
						streamOptimized: streamOpt,
						streamOptExtreme: streamExt,
						hasModchart: mc.hasModchart,
						modchartInfo: mc.info,
						mirrorUrl: mirrorUrl,
						mirrorDlUrl: mirrorDlUrl,
						chartHash: chartHash,
						isSkinRefresh: isSkinRefresh,
						manifest: manSnap
					});
					// pre-warm host's optimized mirror in the background immediately so start match is instant
					// and host plays the exact same optimized version as guests
					if (streamOpt)
						OnlineModSync.prewarmHostOptimizedMirrorAsync(modFolder, manSnap, streamExt);
					if (onSongPreviewReady != null) onSongPreviewReady();
				});
			});
		});
		#end
	}

	public static var currentMatchMirrorUrl:String = '';

	public static function dismissFullModPrompt()
	{
		if (fullModPrompt != null && room != null)
			_dismissedFullModKeys.set(room.id + '|' + fullModPrompt.modFolder + '|' + fullModPrompt.mirrorUrl, true);
		fullModPrompt = null;
		if (onFullModPromptChanged != null) onFullModPromptChanged();
	}

	public static function clearFullModPrompt()
	{
		if (fullModPrompt != null)
		{
			fullModPrompt = null;
			if (onFullModPromptChanged != null) onFullModPromptChanged();
		}
	}
	static var _attemptedMirrorKeys:Map<String, Bool> = new Map();

	static function startAutoMirrorThenP2P(autoPrompt:PendingModPrompt, initPct:Int)
	{
		if (autoPrompt == null || !connected || room == null) return;
		var mirrorUrl = autoPrompt.mirrorUrl != null ? autoPrompt.mirrorUrl.trim() : '';
		var mirrorKey = room.id + '|' + autoPrompt.modFolder + '|' + mirrorUrl;
		var fellBack = false;
		var fallbackToP2P = function(reason:String)
		{
			runOnMain(function()
			{
				if (fellBack || !connected || room == null) return;
				fellBack = true;
				if (reason != null && reason.length > 0 && !inMatch)
					pushLocalSystemChat('Mirror failed ($reason) — switching to P2P...');
				pendingModPrompt = null;
				sendJson({
					t: 'modStatus',
					state: 'downloading',
					percent: initPct,
					missingFiles: autoPrompt.missingIndices.length,
					missingBytes: autoPrompt.missingBytes
				});
				sendJson({t: 'modRequest', files: autoPrompt.missingIndices, dropReuse: true});
				if (onModPromptChanged != null) onModPromptChanged();
			});
		};

		if (mirrorUrl.length == 0 || _attemptedMirrorKeys.exists(mirrorKey))
		{
			fallbackToP2P(mirrorUrl.length > 0 ? 'previous mirror attempt incomplete' : '');
			return;
		}
		_attemptedMirrorKeys.set(mirrorKey, true);
		pendingModPrompt = null;
		sendJson({
			t: 'modStatus',
			state: 'downloading',
			percent: initPct,
			missingFiles: autoPrompt.missingIndices.length,
			missingBytes: autoPrompt.missingBytes
		});
		if (onModPromptChanged != null) onModPromptChanged();

		var onMirrorInstalled = function(_:String)
		{
			runOnMain(function()
			{
				if (connected && room != null) requestSongResync(false);
			});
		};
		var existing = online.mods.GameBananaClient.findTaskByModUrl(mirrorUrl);
		if (existing != null && !existing.done)
		{
			existing.onInstalled = onMirrorInstalled;
			existing.onFailed = fallbackToP2P;
			return;
		}
		if (!inMatch)
			pushLocalSystemChat('Trying mirror download for ${autoPrompt.modTitle}...');

		var mirrorDlUrl = autoPrompt.mirrorDlUrl != null ? online.mods.GameBananaClient.sanitizeDlUrl(autoPrompt.mirrorDlUrl) : '';
		if (mirrorDlUrl.length > 0)
		{
			online.mods.GameBananaClient.startBackgroundDownload(mirrorDlUrl, autoPrompt.modFolder + '.zip', autoPrompt.modTitle, mirrorUrl, onMirrorInstalled, fallbackToP2P);
			return;
		}
		if (online.mods.GameBananaClient.isGoogleDriveFolderUrl(mirrorUrl))
		{
			online.mods.GameBananaClient.startGoogleDriveFolderDownload(mirrorUrl, autoPrompt.modTitle, onMirrorInstalled, fallbackToP2P);
			return;
		}
		if (online.mods.GameBananaClient.isGoogleDriveUrl(mirrorUrl))
		{
			online.mods.GameBananaClient.startGoogleDriveDownload(mirrorUrl, autoPrompt.modTitle, onMirrorInstalled, fallbackToP2P);
			return;
		}
		if (online.mods.GameBananaClient.isMediaFireUrl(mirrorUrl))
		{
			// MediaFire needs an interactive user click in the isolated browser; never pop a surprise window mid-room.
			fallbackToP2P('manual browser mirror — use Mirror button');
			return;
		}
		var mId = online.mods.GameBananaClient.extractModIdFromUrl(mirrorUrl);
		if (mId <= 0)
		{
			fallbackToP2P('unsupported link');
			return;
		}
		online.mods.GameBananaClient.getModDownloads(mId, function(page, err)
		{
			if (err != null || page == null || page.files == null || page.files.length == 0)
			{
				fallbackToP2P(err != null ? err : 'no mirror files');
				return;
			}
			var chosen:online.mods.GameBananaClient.GBDownloadFile = null;
			var fallbackSupported:online.mods.GameBananaClient.GBDownloadFile = null;
			var wantMobile:Bool = #if mobile true #else false #end;
			for (f in page.files)
			{
				if (f == null || !f.supported || f.url == null || f.url.length == 0) continue;
				if (fallbackSupported == null) fallbackSupported = f;
				var meta = ((f.name != null ? f.name : '') + ' ' + (f.description != null ? f.description : '')).toLowerCase();
				var isMob = (meta.indexOf('mobile') >= 0 || meta.indexOf('android') >= 0);
				if (wantMobile ? isMob : !isMob)
				{
					chosen = f;
					break;
				}
			}
			if (chosen == null) chosen = fallbackSupported;
			if (chosen == null)
			{
				fallbackToP2P('unsupported archive');
				return;
			}
			online.mods.GameBananaClient.startBackgroundDownload(chosen.url, chosen.name, autoPrompt.modTitle, mirrorUrl, onMirrorInstalled, fallbackToP2P);
		});
	}

	public static function acceptModDownload()
	{
		if (pendingModPrompt == null || !connected || room == null) return;
		var prompt = pendingModPrompt;
		_lastRequestedIndices = prompt.missingIndices.copy();
		_lastRequestedBytes = prompt.missingBytes;
		_lastRequestedIsTemp = prompt.isTemporaryCache;
		_lastRequestedIsOpt = prompt.streamOptimized;
		pendingModPrompt = null;
		if (onModPromptChanged != null) onModPromptChanged();
		sendJson({t: 'modRequest', files: prompt.missingIndices, dropReuse: true});
	}

	public static function triggerDirectFallbackFromMirror(?reason:String = '')
	{
		if (pendingModPrompt != null)
		{
			if (!inMatch && reason != null && reason.length > 0)
				pushLocalSystemChat('Mirror failed ($reason). Switching to direct download...');
			acceptModDownload();
		}
		else if (connected && room != null)
		{
			requestSongResync(false);
		}
	}

	public static function declineModDownload()
	{
		if (pendingModPrompt == null) return;
		pendingModPrompt = null;
		if (onModPromptChanged != null) onModPromptChanged();
		if (connected && room != null)
			sendJson({t: 'modStatus', state: 'declined', percent: 0});
	}

	public static function cancelActiveTransfer()
	{
		#if sys
		var snap = OnlineModSync.getProgressSnapshot();
		var wasGuestDownload = snap.active && !snap.isUploading && snap.transferId != 'host_opt';
		var wasCloudDrop = (snap.transport == 'DROP') || hasActiveCloudDropDownloads() || (snap.transferId.length > 0 && isCloudDropTransferInFlight(snap.transferId));
		if (snap.active && snap.transferId.length > 0 && connected)
			sendJson({t: 'modCancel', transferId: snap.transferId, reason: 'cancelled_by_user'});
		OnlineModSync.cancelAll();
		OnlineP2PTransfer.cancelAll();
		clearCloudDropQueue();
		if (snap.active && snap.transferId.length > 0 && snap.transferId != 'host_opt')
		{
			var modeLbl = wasCloudDrop ? 'Cloud Drop' : 'P2P';
			OnlineModSync.addTransferLog('$modeLbl cancelado manualmente por el usuario (${snap.transferId}, ${snap.percent}%)');
			recordNetMetric(wasCloudDrop ? 'cloud_cancelled_user' : 'p2p_cancelled_user', {
				role: snap.isUploading ? 'host' : 'guest',
				mod: snap.modFolder,
				song: room != null ? room.song : '',
				reason: 'cancelled_by_user (${snap.percent}%)'
			});
		}
		if (wasGuestDownload && _lastCancelledPrompt != null && !isSongProvider())
		{
			pendingModPrompt = _lastCancelledPrompt;
			if (connected && room != null)
				sendJson({
					t: 'modStatus',
					state: 'need_confirm',
					percent: 0,
					missingFiles: pendingModPrompt.missingIndices.length,
					missingBytes: pendingModPrompt.missingBytes
				});
			if (onModPromptChanged != null) onModPromptChanged();
		}
		#end
		if (onRoomUpdated != null) onRoomUpdated();
	}

	public static function startMatch()
	{
		if (!connected || room == null || !isHost() || inMatch) return;
		if (!areAllNonHostPlayersLobbyReady())
		{
			if (onErrorMessage != null) onErrorMessage('All other players must mark Ready first!');
			return;
		}

		var startPayload:Dynamic = {
			t: 'startMatch',
			hostDisableNoteRGB: backend.ClientPrefs.data.disableNoteRGB,
			hostDisableNoteRGBPixel: backend.ClientPrefs.data.disableNoteRGBPixel,
			hostColorlessNotes: backend.ClientPrefs.data.colorlessNotes,
			hostDisableSplashRGB: backend.ClientPrefs.data.disableSplashRGB,
			hostNoteColorScope: backend.ClientPrefs.data.noteColorScope
		};
		if (isSongProvider())
			startPayload.overchart = backend.OverchartUtil.getConfiguredLevel();

		// check host's optimized mirror is ready when stream-opt is enabled
		// so everyone sees & hears the exact same optimized assets
		#if sys
		if (isSongProvider() && !room.isBaseSong && room.streamOptimized && room.modFolder != null && room.modFolder.length > 0 && currentManifest.length > 0 && OnlineModSync.hasPermanentMod(room.modFolder))
		{
			OnlineModSync.ensureHostOptimizedMirrorAsync(room.modFolder, currentManifest, function(_)
			{
				if (connected && room != null && isHost() && !inMatch)
					sendJson(startPayload);
			}, isStreamOptExtreme());
			return;
		}
		#end
		sendJson(startPayload);
	}

	public static function isHost():Bool
	{
		return room != null && myId.length > 0 && room.hostId == myId;
	}

	public static function canSelectSong():Bool
	{
		if (room == null || myId.length == 0) return false;
		return room.hostId == myId || (room.songSelectorId != null && room.songSelectorId == myId);
	}

	public static function isSongProvider():Bool
	{
		if (room == null || myId.length == 0) return false;
		if (room.songProviderId != null && room.songProviderId.length > 0)
			return room.songProviderId == myId;
		return room.hostId == myId;
	}

	public static function isInMatch():Bool
	{
		return connected && room != null && inMatch;
	}

	public static function isNoFail():Bool
	{
		return matchNoFail;
	}

	public static function isModchartsDisabled():Bool
	{
		return isInMatch() && matchDisableModcharts;
	}

	public static function isNotesOnlyMode():Bool
	{
		return isInMatch() && matchNotesOnly;
	}

	public static function isTurnCountdownEnabled():Bool
	{
		if (isInMatch()) return matchTurnCountdown;
		return backend.ClientPrefs.data.turnCountdown;
	}

	static function buildOnlineManifestAllowMap(manifest:Array<ModManifestEntry>):Map<String, Bool>
	{
		var allowMap:Map<String, Bool> = new Map();
		if (manifest == null) return allowMap;
		for (entry in manifest)
		{
			if (entry != null && entry.p != null && entry.p.length > 0)
			{
				var np = entry.p.trim().replace('\\', '/').toLowerCase();
				while (np.startsWith('/')) np = np.substr(1);
				if (np.length > 0)
				{
					allowMap.set(np, true);
					// also allow ancestor directory prefixes (e.g. "data", "data/s.a.b", "songs/s.a.b")
					// so directory scans like Song.getChart's dotted-folder lookup work in Song-Only mode
					var slashIdx:Int = np.indexOf('/');
					while (slashIdx > 0)
					{
						allowMap.set(np.substr(0, slashIdx), true);
						slashIdx = np.indexOf('/', slashIdx + 1);
					}
				}
			}
		}
		return allowMap;
	}

	public static function isFairPlayLockEnabled():Bool
	{
		return !isInMatch() || matchFairPlayLock;
	}

	public static function normalizeShadersPolicy(?policy:String, ?legacyDisable:Null<Bool>):String
	{
		if (policy != null)
		{
			switch (policy.trim().toLowerCase())
			{
				case 'on' | 'force_on' | 'enabled':
					return 'on';
				case 'off' | 'force_off' | 'disabled':
					return 'off';
				case 'user' | 'choice':
					return (legacyDisable == true) ? 'off' : 'user';
				case 'default':
					return (legacyDisable == true) ? 'off' : 'on';
			}
		}
		return (legacyDisable == true) ? 'off' : 'on';
	}

	public static function getRoomShadersPolicy(?r:OnlineRoomData):String
	{
		var target = (r != null) ? r : room;
		if (target == null) return 'on';
		return normalizeShadersPolicy(target.shadersPolicy, target.disableShaders);
	}

	public static function getRoomSideMode(?r:OnlineRoomData):String
	{
		var target = (r != null) ? r : room;
		if (target == null || target.sideMode == null) return 'auto';
		var sm = target.sideMode.trim().toLowerCase();
		return (sm == 'bf' || sm == 'dad') ? sm : 'auto';
	}

	public static function areShadersDisabled():Bool
	{
		return isInMatch() && matchShadersPolicy == 'off';
	}

	public static function areShadersForcedOn():Bool
	{
		return isInMatch() && matchShadersPolicy == 'on';
	}

	public static function applyMatchShadersOverride()
	{
		if (isInMatch() && backend.ClientPrefs.data != null && (matchShadersPolicy == 'off' || matchShadersPolicy == 'on'))
		{
			if (_savedShadersPref == null)
				_savedShadersPref = backend.ClientPrefs.data.shaders;
			backend.ClientPrefs.data.shaders = (matchShadersPolicy == 'on');
		}
		else
		{
			restoreMatchShadersOverride();
		}
	}

	public static function hasMatchShadersOverride():Bool
	{
		return _savedShadersPref != null;
	}

	public static function getSavedShadersPref():Bool
	{
		return _savedShadersPref != null ? _savedShadersPref : (backend.ClientPrefs.data != null ? backend.ClientPrefs.data.shaders : true);
	}

	public static function restoreMatchShadersOverride()
	{
		if (_savedShadersPref != null && backend.ClientPrefs.data != null)
		{
			backend.ClientPrefs.data.shaders = _savedShadersPref;
		}
		_savedShadersPref = null;
	}

	public static function getEffectiveNoteColorScope():String
	{
		if (isInMatch())
			return (matchHostNoteColorScope != null && matchHostNoteColorScope.length > 0) ? matchHostNoteColorScope : 'All';
		return (backend.ClientPrefs.data != null && backend.ClientPrefs.data.noteColorScope != null && backend.ClientPrefs.data.noteColorScope.length > 0)
			? backend.ClientPrefs.data.noteColorScope
			: 'All';
	}

	public static function isNoteColorScopeMatched(?inMenuPreview:Bool = false):Bool
	{
		if (inMenuPreview) return true;
		if (!isInMatch() && FlxG.state != null && Std.isOfType(FlxG.state, options.OptionsState) && !options.OptionsState.onPlayState)
			return true;
		var scope:String = getEffectiveNoteColorScope();
		if (scope == 'Mods Only')
			return backend.ClientPrefs.isCurrentSongMod();
		if (scope == 'Base Game Only')
			return !backend.ClientPrefs.isCurrentSongMod();
		return true;
	}

	public static function getEffectiveDisableNoteRGB(isPixel:Bool = false):Bool
	{
		if (isInMatch())
			return isPixel ? matchHostDisableNoteRGBPixel : matchHostDisableNoteRGB;
		return isPixel ? backend.ClientPrefs.data.disableNoteRGBPixel : backend.ClientPrefs.data.disableNoteRGB;
	}

	public static function getEffectiveColorlessNotes():Bool
	{
		if (isInMatch())
			return matchHostColorlessNotes;
		return backend.ClientPrefs.data.colorlessNotes;
	}

	public static function getEffectiveDisableSplashRGB(?inMenuPreview:Bool = false):Bool
	{
		var raw:Bool = isInMatch() ? matchHostDisableSplashRGB : backend.ClientPrefs.data.disableSplashRGB;
		if (!raw) return false;
		return isNoteColorScopeMatched(inMenuPreview);
	}

	public static function getLocalPlayer():OnlinePlayer
	{
		if (room == null || room.members == null) return null;
		for (m in room.members)
			if (m.id == myId) return m;
		return null;
	}

	public static function getActivePlayers():Array<OnlinePlayer>
	{
		var out:Array<OnlinePlayer> = [];
		if (room != null && room.members != null)
		{
			for (m in room.members)
				if (!m.isSpectator) out.push(m);
		}
		return out;
	}

	public static function getRemotePlayer():OnlinePlayer
	{
		if (room == null || room.members == null) return null;
		var mySide = playsAsBF();
		for (m in room.members)
			if (m.id != myId && !m.isSpectator && m.bfSide != mySide) return m;
		for (m in room.members)
			if (m.id != myId && !m.isSpectator) return m;
		return null;
	}

	public static function hasRemoteOpponent():Bool
	{
		if (!isInMatch() || room == null) return false;
		if (getRoomSideMode() != 'auto') return false;
		var mySide = playsAsBF();
		for (m in room.members)
			if (m.id != myId && !m.isSpectator && m.bfSide != mySide && m.leftMatch != true && m.ended != true) return true;
		return false;
	}

	public static function playsAsBF():Bool
	{
		var me = getLocalPlayer();
		return me != null ? me.bfSide : true;
	}

	public static function sendPlayerReady()
	{
		if (isInMatch() && !isPassiveSpectator()) sendJson({t: 'playerReady'});
	}

	public static function updateLocalLiveScore(score:Int, misses:Int, acc:Float)
	{
		var row = liveScores.get(myId);
		if (row != null)
		{
			row.score = score;
			row.misses = misses;
			row.accuracy = acc;
		}
	}

	public static function sendFpsUpdate(fps:Int)
	{
		if (!isInMatch() || isPassiveSpectator()) return;
		var clamped = Std.int(Math.max(0, Math.min(9999, fps)));
		_lastSentFps = clamped;
		var row = liveScores.get(myId);
		if (row != null) row.fps = clamped;
		sendJson({t: 'fpsUpdate', fps: clamped});
	}

	public static function sendNoteHit(strumTime:Float, noteData:Int, isSustain:Bool, rating:String, score:Int, misses:Int, maxCombo:Int, sicks:Int, goods:Int, bads:Int, shits:Int, acc:Float, ?anim:String = '', ?isGF:Bool = false, ?special:Bool = false)
	{
		if (!isInMatch() || isPassiveSpectator()) return;
		updateLocalLiveScore(score, misses, acc);
		var payload:Dynamic = {
			t: 'noteHit',
			time: strumTime,
			data: noteData,
			sus: isSustain,
			rating: rating,
			score: score,
			misses: misses,
			acc: Math.round(acc * 100.0) / 100.0
		};
		if (anim != null && anim.length > 0)
		{
			payload.anim = anim;
			if (isGF) payload.gf = true;
			if (special) payload.special = true;
		}
		sendJson(payload);
		sendGameplayDatagram(payload);
	}

	public static function sendNoteMiss(strumTime:Float, noteData:Int, isSustain:Bool, score:Int, misses:Int, acc:Float)
	{
		if (!isInMatch() || isPassiveSpectator()) return;
		updateLocalLiveScore(score, misses, acc);
		var payload:Dynamic = {
			t: 'noteMiss',
			time: strumTime,
			data: noteData,
			sus: isSustain,
			score: score,
			misses: misses,
			acc: acc,
			fps: _lastSentFps
		};
		sendJson(payload);
		sendGameplayDatagram(payload);
	}

	public static function sendStrumPlay(anim:String, data:Int, reset:Float = 0)
	{
		if (!isInMatch() || isPassiveSpectator()) return;
		var payload:Dynamic = {t: 'strumPlay', anim: anim, data: data, reset: reset};
		sendJson(payload);
		sendGameplayDatagram(payload);
	}

	public static function sendCharPlay(anim:String, isGF:Bool = false, special:Bool = false)
	{
		if (!isInMatch() || isPassiveSpectator()) return;
		var payload:Dynamic = {t: 'charPlay', anim: anim, gf: isGF, special: special};
		sendJson(payload);
		sendGameplayDatagram(payload);
	}

	public static function sendClockSync(canonicalSongPos:Float)
	{
		if (!isInMatch() || !isHost()) return;
		if (_hasServerClockSync)
			sendJson({t: 'clockSync', pos: canonicalSongPos, serverTs: getServerTimeMs()});
		else
			sendJson({t: 'clockSync', pos: canonicalSongPos});
	}

	public static function sendMechKey(key:String)
	{
		if (!isInMatch() || key == null) return;
		var clean = key.trim().toUpperCase();
		if (clean != 'SPACE' && clean != 'SHIFT') return;
		sendJson({t: 'mechKey', key: clean});
	}

	public static function sendMechAction(action:String, dodged:Bool = false, ms:Int = 0, songPos:Float = 0.0)
	{
		if (!isInMatch() || isPassiveSpectator() || action == null || action.length == 0) return;
		sendJson({
			t: 'charPlay',
			anim: '__mech_' + action,
			dodged: dodged,
			ms: ms,
			songPos: songPos,
			gf: false,
			special: true
		});
	}

	public static function consumeBufferedStartSong():Dynamic
	{
		var tmp = _bufferedStartSong;
		_bufferedStartSong = null;
		return tmp;
	}

	public static function sendPlayerEnded(score:Int, misses:Int, accuracy:Float, sicks:Int, goods:Int, bads:Int, shits:Int, maxCombo:Int, ratingFC:String)
	{
		if (!isInMatch()) return;
		updateLocalLiveScore(score, misses, accuracy);
		sendJson({
			t: 'playerEnded',
			score: score,
			misses: misses,
			accuracy: accuracy,
			sicks: sicks,
			goods: goods,
			bads: bads,
			shits: shits,
			maxCombo: maxCombo,
			ratingFC: ratingFC
		});
	}

	public static function buildFallbackMatchResults(score:Int, misses:Int, accuracy:Float, sicks:Int, goods:Int, bads:Int, shits:Int, maxCombo:Int, ratingFC:String):OnlineMatchResultsData
	{
		inMatch = false;
		backend.Mods.onlineModCacheRoot = '';
		backend.Mods.onlineStrictCacheOnly = false;
		backend.Mods.onlineManifestAllowed = null;
		backend.VSliceModCompat.onlineForceActive = false;
		backend.CNECompact.onlineForceActive = false;
		restoreMatchShadersOverride();

		var rows:Array<OnlineResultRow> = [];
		var seenIds:Map<String, Bool> = new Map();
		if (room != null && room.members != null)
		{
			for (m in room.members)
			{
				if (m == null || m.isSpectator) continue;
				seenIds.set(m.id, true);
				var live = liveScores.get(m.id);
				var isMe = (m.id == myId);
				var rowScore:Int = isMe ? score : ((live != null) ? live.score : m.score);
				var rowMisses:Int = isMe ? misses : ((live != null) ? live.misses : m.misses);
				var rowAcc:Float = isMe ? accuracy : ((live != null) ? live.accuracy : m.accuracy);
				var rowFC:String = isMe ? ratingFC : (m.leftMatch == true ? 'Left' : '');
				rows.push({
					id: m.id,
					name: m.name,
					displayName: formatMemberDisplay(m),
					isAccount: m.isAccount,
					bfSide: m.bfSide,
					slotIndex: m.slotIndex,
					skin: (live != null && live.skin != null && live.skin.length > 0) ? live.skin : m.skin,
					score: rowScore,
					misses: rowMisses,
					accuracy: rowAcc,
					sicks: isMe ? sicks : 0,
					goods: isMe ? goods : 0,
					bads: isMe ? bads : 0,
					shits: isMe ? shits : 0,
					maxCombo: isMe ? maxCombo : 0,
					ratingFC: rowFC
				});
			}
		}
		for (live in liveScores)
		{
			if (live == null || seenIds.exists(live.id)) continue;
			var isMe = (live.id == myId);
			rows.push({
				id: live.id,
				name: live.name,
				displayName: resolveDisplayName(live.id, live.name),
				isAccount: isMe ? isLoggedIn() : null,
				bfSide: live.bfSide,
				slotIndex: live.slotIndex,
				skin: live.skin,
				score: isMe ? score : live.score,
				misses: isMe ? misses : live.misses,
				accuracy: isMe ? accuracy : live.accuracy,
				sicks: isMe ? sicks : 0,
				goods: isMe ? goods : 0,
				bads: isMe ? bads : 0,
				shits: isMe ? shits : 0,
				maxCombo: isMe ? maxCombo : 0,
				ratingFC: isMe ? ratingFC : ''
			});
		}

		var winCond:String = (room != null && room.winCondition != null) ? room.winCondition : matchWinCondition;
		rows.sort(function(a:OnlineResultRow, b:OnlineResultRow):Int
		{
			var aLeft:Int = (a.ratingFC == 'Left') ? 1 : 0;
			var bLeft:Int = (b.ratingFC == 'Left') ? 1 : 0;
			if (aLeft != bLeft) return aLeft - bLeft;
			if (winCond == 'accuracy')
			{
				if (Math.abs(b.accuracy - a.accuracy) > 0.001) return b.accuracy > a.accuracy ? 1 : -1;
				if (a.misses != b.misses) return a.misses - b.misses;
				return b.score - a.score;
			}
			if (winCond == 'misses')
			{
				if (a.misses != b.misses) return a.misses - b.misses;
				if (Math.abs(b.accuracy - a.accuracy) > 0.001) return b.accuracy > a.accuracy ? 1 : -1;
				return b.score - a.score;
			}
			if (b.score != a.score) return b.score - a.score;
			if (Math.abs(b.accuracy - a.accuracy) > 0.001) return b.accuracy > a.accuracy ? 1 : -1;
			return a.misses - b.misses;
		});

		var bfSum = 0;
		var dadSum = 0;
		for (r in rows)
		{
			if (r.bfSide) bfSum += r.score;
			else dadSum += r.score;
		}
		var winId:String = rows.length > 0 ? rows[0].id : myId;

		lastResults = {
			song: room != null ? room.song : '',
			diff: room != null ? room.diff : '',
			modFolder: room != null ? room.modFolder : '',
			winCondition: winCond,
			winnerId: winId,
			bfTeamScore: bfSum,
			dadTeamScore: dadSum,
			results: rows
		};
		return lastResults;
	}

	public static function sendReturnLobby()
	{
		if (isInMatch() && isHost())
			sendJson({t: 'returnLobby'});
	}

	public static function exitMatchToLobby()
	{
		if (isInMatch())
		{
			var localRow = liveScores.get(myId);
			sendJson({
				t: 'playerEnded',
				leftMatch: true,
				score: localRow != null ? localRow.score : 0,
				misses: localRow != null ? localRow.misses : 0,
				accuracy: localRow != null ? localRow.accuracy : 0,
				sicks: 0,
				goods: 0,
				bads: 0,
				shits: 0,
				maxCombo: 0,
				ratingFC: 'Left'
			});
		}
		inMatch = false;
		backend.Mods.onlineModCacheRoot = '';
		backend.Mods.onlineStrictCacheOnly = false; backend.Mods.onlineManifestAllowed = null;
		backend.VSliceModCompat.onlineForceActive = false; backend.CNECompact.onlineForceActive = false;
		restoreMatchShadersOverride();
	}

	public static function sendVoiceConsent(accepted:Bool)
	{
		if (!connected) return;
		sendJson({t: 'setVoiceConsent', accepted: accepted});
	}

	public static function sendVoiceOffer(toId:String, endpoints:Array<OnlineP2PTransfer.P2PEndpoint>)
	{
		if (!connected || endpoints == null || endpoints.length == 0) return;
		if (toId != null && toId.length > 0)
			sendJson({t: 'voiceOffer', to: toId, endpoints: endpoints});
		else
			sendJson({t: 'voiceOffer', endpoints: endpoints});
	}

	static var _usedCloudDropThisSession:Bool = false;

	public static function recordNetMetric(ev:String, ?opts:Dynamic)
	{
		OnlineServerExt.onNetMetric(ev, opts);
	}

	public static function recordTransferDiag(kind:String, summary:String, details:String)
	{
		OnlineServerExt.onTransferDiag(kind, summary, details);
	}

	public static function recordDiag(kind:String, summary:String, details:String)
	{
		OnlineServerExt.onEngineDiag(kind, summary, details);
	}

	public static function sendVoiceBinaryPacket(data:Bytes)
	{
		if (!connected || ws == null || data == null || data.length < 4) return;
		ws.sendBinary(data);
	}

	public static function clearUiCallbacks()
	{
		onConnectedChanged = null;
		onServerStatsUpdated = null;
		onRoomListUpdated = null;
		onRoomJoined = null;
		onRoomUpdated = null;
		onLeftRoom = null;
		onChatAdded = null;
		onErrorMessage = null;
		onRoomPasswordRequired = null;
		onDetailedError = null;
		onSyncNotice = null;
		OnlineVoiceChat.onVoiceNotice = null;
		OnlineVoiceChat.onNeedConsentModal = null;
		onModPromptChanged = null;
		onLobbyPose = null;
		onLobbyEmote = null;
		onLobbyMove = null;
		onSongPreviewReady = null;
		onEnterPlayState = null;
		onAccountUpdated = null;
		onAuthError = null;
		onFriendsUpdated = null;
		onFriendNotice = null;
		onRoomInviteReceived = null;
		onServerUpdate = null;
		_pendingConnectAction = null;
	}

	public static function clearGameplayCallbacks()
	{
		onReadyProgress = null;
		onStartSong = null;
		onRemoteNoteHit = null;
		onRemoteNoteMiss = null;
		onRemoteStrumPlay = null;
		onRemoteCharPlay = null;
		onMatchEmote = null;
		onClockSync = null;
		onRemoteMechKey = null;
		onRemoteMechAction = null;
		onRemoteFpsUpdate = null;
		onMatchResults = null;
		onReturnLobby = null;
		onInGameChatAdded = null;
		onServerUpdate = null;
		_bufferedStartSong = null;
	}

	public static function launchPlayStateFromMatch(data:Dynamic)
	{
		inMatch = true;
		matchNoFail = (data.noFail != null) ? (data.noFail == true) : true;
		matchAllowSkins = (data.allowSkins != null) ? (data.allowSkins == true) : true;
		matchDisableModcharts = (data.disableModcharts != null) ? (data.disableModcharts == true) : false;
		matchNotesOnly = (data.notesOnly != null) ? (data.notesOnly == true) : (room != null && room.notesOnly == true);
		matchTurnCountdown = (data.turnCountdown != null) ? (data.turnCountdown == true) : (room == null || room.turnCountdown != false);
		matchFairPlayLock = (data.fairPlayLock != null) ? (data.fairPlayLock == true) : false;
		var rawPol:String = (data.shadersPolicy != null) ? Std.string(data.shadersPolicy) : (room != null ? room.shadersPolicy : null);
		var rawDis:Null<Bool> = (data.disableShaders != null) ? (data.disableShaders == true) : (room != null ? room.disableShaders : null);
		matchShadersPolicy = normalizeShadersPolicy(rawPol, rawDis);
		matchDisableShaders = (matchShadersPolicy == 'off');
		applyMatchShadersOverride();
		matchHostDisableNoteRGB = (data.hostDisableNoteRGB != null)
			? (data.hostDisableNoteRGB == true)
			: ((room != null && room.hostDisableNoteRGB != null) ? (room.hostDisableNoteRGB == true) : backend.ClientPrefs.data.disableNoteRGB);
		matchHostDisableNoteRGBPixel = (data.hostDisableNoteRGBPixel != null)
			? (data.hostDisableNoteRGBPixel == true)
			: ((room != null && room.hostDisableNoteRGBPixel != null) ? (room.hostDisableNoteRGBPixel == true) : backend.ClientPrefs.data.disableNoteRGBPixel);
		matchHostColorlessNotes = (data.hostColorlessNotes != null)
			? (data.hostColorlessNotes == true)
			: ((room != null && room.hostColorlessNotes != null) ? (room.hostColorlessNotes == true) : backend.ClientPrefs.data.colorlessNotes);
		matchHostDisableSplashRGB = (data.hostDisableSplashRGB != null)
			? (data.hostDisableSplashRGB == true)
			: ((room != null && room.hostDisableSplashRGB != null) ? (room.hostDisableSplashRGB == true) : backend.ClientPrefs.data.disableSplashRGB);
		matchHostNoteColorScope = (data.hostNoteColorScope != null && Std.string(data.hostNoteColorScope).length > 0)
			? Std.string(data.hostNoteColorScope)
			: ((room != null && room.hostNoteColorScope != null && room.hostNoteColorScope.length > 0) ? room.hostNoteColorScope : backend.ClientPrefs.data.noteColorScope);
		matchWinCondition = (data.winCondition != null) ? Std.string(data.winCondition) : 'score';
		remoteScore = 0;
		remoteMisses = 0;
		remoteAccuracy = 100.0;
		lastMatchBfChar = '';
		lastMatchDadChar = '';
		lastMatchBfIcon = '';
		lastMatchDadIcon = '';
		lastMatchBfIconPath = '';
		lastMatchDadIconPath = '';
		lastMatchSongBfChar = '';
		lastMatchSongDadChar = '';
		lastMatchSongBfIcon = '';
		lastMatchSongDadIcon = '';

		_lastSentFps = 0;
		liveScores.clear();
		if (Std.isOfType(data.players, Array))
		{
			for (rawP in (cast data.players : Array<Dynamic>))
			{
				var pid = Std.string(rawP.id);
				var pBf = rawP.bfSide == true;
				var pSlot:Int = rawP.slotIndex != null ? Std.int(rawP.slotIndex) : 0;
				var pSkin:String = rawP.skin != null ? Std.string(rawP.skin) : '';
				var pAllowSwap:Bool = (rawP.allowCharSwap != null) ? (rawP.allowCharSwap == true) : true;
				liveScores.set(pid, {
					id: pid,
					name: Std.string(rawP.name),
					bfSide: pBf,
					slotIndex: pSlot,
					skin: pSkin,
					allowCharSwap: pAllowSwap,
					score: 0,
					misses: 0,
					accuracy: 100.0,
					fps: 0
				});
				if (room != null && room.members != null)
				{
					for (rm in room.members)
					{
						if (rm != null && rm.id == pid)
						{
							rm.bfSide = pBf;
							rm.slotIndex = pSlot;
							if (pSkin.length > 0 || rm.skin == null) rm.skin = pSkin;
							rm.allowCharSwap = pAllowSwap;
							break;
						}
					}
				}
			}
		}

		var opp = getRemotePlayer();
		remoteName = opp != null ? opp.name : 'Opponent';
		FlxG.autoPause = false;

		var modFolder:String = data.modFolder != null ? Std.string(data.modFolder) : '';
		var isBaseSong = data.isBaseSong == true;
		var rawPortKeys:Int = (data.portKeys != null)
			? Std.int(Math.round(parseFloatField(data.portKeys, 0)))
			: ((room != null && room.portKeys != null) ? room.portKeys : 0);
		matchPortKeys = (rawPortKeys >= 1 && rawPortKeys <= 9) ? rawPortKeys : 0;
		var rawOverchart:Int = (data.overchart != null)
			? Std.int(Math.round(parseFloatField(data.overchart, 0)))
			: ((room != null && room.overchart != null) ? room.overchart : 0);
		matchOverchart = (rawOverchart >= 1 && rawOverchart <= 3) ? rawOverchart : 0;
		var syncMode:String = data.syncMode != null ? Std.string(data.syncMode) : 'song';
		var streamOpt = data.streamOptimized == true;
		var streamExt:Bool = streamOpt && ((data.streamOptExtreme != null) ? (data.streamOptExtreme == true) : isStreamOptExtreme());
		var providerId:String = data.songProviderId != null ? Std.string(data.songProviderId) : '';
		var isProvider:Bool = providerId.length > 0 ? (providerId == myId) : isHost();
		var songPath:String = data.songPath != null ? Std.string(data.songPath) : backend.Paths.formatToSongPath(Std.string(data.song));
		var diffStr:String = data.diff != null ? Std.string(data.diff) : 'Hard';
		var diffList:Array<String> = [];
		if (Std.isOfType(data.diffList, Array))
		{
			for (d in (cast data.diffList : Array<Dynamic>)) diffList.push(Std.string(d));
		}
		if (diffList.length == 0) diffList = ['Easy', 'Normal', 'Hard'];

		var targetWeekName:String = data.weekName != null ? Std.string(data.weekName) : '';
		var songTitleStr:String = data.song != null ? Std.string(data.song) : songPath;
		var isPassive = (data.passive == true) || isPassiveSpectator();

		// determine exact mod directory + temporary modsCache override & strict integrity isolation
		backend.Mods.onlineModCacheRoot = '';
		backend.Mods.onlineStrictCacheOnly = false; backend.Mods.onlineManifestAllowed = null;
		var effectiveModFolder:String = modFolder;
		var resolvedVtEarly:String = resolveRoomVoiceTrack(room, data);
		var baseOverlayModEarly = '';
		var baseOverlayFromCache = false;

		if (isBaseSong)
		{
			#if (sys && MODS_ALLOWED)
			if (resolvedVtEarly.length > 0)
			{
				baseOverlayModEarly = backend.VSliceModCompat.resolveVoiceTrackOverlayMod('', songTitleStr, resolvedVtEarly);
				if (baseOverlayModEarly.length == 0 && songPath != songTitleStr)
					baseOverlayModEarly = backend.VSliceModCompat.resolveVoiceTrackOverlayMod('', songPath, resolvedVtEarly);
			}
			#end
			if (baseOverlayModEarly.length > 0)
			{
				effectiveModFolder = checkLocalBaseSongExists(songPath, diffStr) ? '' : OnlineModSync.BASE_ONLINE_MOD_FOLDER;
			}
			else if (resolvedVtEarly.length > 0)
			{
				#if sys
				var baseCacheRoot = OnlineModSync.getGuestTargetRoot(OnlineModSync.BASE_ONLINE_MOD_FOLDER, true) + '/';
				var hasStreamedOverlay = sys.FileSystem.exists(baseCacheRoot)
					&& (backend.VSliceModCompat.isVSliceDiskDir(baseCacheRoot) || sys.FileSystem.exists(baseCacheRoot + 'data/songs'));
				if (hasStreamedOverlay)
				{
					effectiveModFolder = OnlineModSync.BASE_ONLINE_MOD_FOLDER;
					backend.Mods.onlineModCacheRoot = baseCacheRoot;
					backend.Mods.onlineStrictCacheOnly = false;
					baseOverlayFromCache = true;
				}
				else
				#end
				{
					effectiveModFolder = checkLocalBaseSongExists(songPath, diffStr) ? '' : OnlineModSync.BASE_ONLINE_MOD_FOLDER;
				}
			}
			else
			{
				effectiveModFolder = checkLocalBaseSongExists(songPath, diffStr) ? '' : OnlineModSync.BASE_ONLINE_MOD_FOLDER;
			}
		}
		else if (modFolder.length > 0)
		{
			#if sys
			OnlineModSync.touchModCache(modFolder);
			if (isProvider)
			{
				var hasPermMod:Bool = OnlineModSync.hasPermanentMod(modFolder);
				if (streamOpt && hasPermMod)
				{
					var optRoot = OnlineModSync.getHostOptMirrorRoot(modFolder, streamExt) + '/';
					if (sys.FileSystem.exists(optRoot))
						backend.Mods.onlineModCacheRoot = optRoot;
				}
				if (!hasPermMod)
				{
					// host/Provider migration fallback: if original host left and promoted host only has
					// the mod cached in modsCache/, load & serve from modsCache/ in strict cache mode
					var cacheRoot = OnlineModSync.getGuestTargetRoot(modFolder, true) + '/';
					if (sys.FileSystem.exists(cacheRoot) && sys.FileSystem.isDirectory(cacheRoot))
					{
						backend.Mods.onlineModCacheRoot = cacheRoot;
						backend.Mods.onlineStrictCacheOnly = true;
					}
					else if (streamOpt)
					{
						var optRoot = OnlineModSync.getHostOptMirrorRoot(modFolder, streamExt) + '/';
						if (sys.FileSystem.exists(optRoot) && sys.FileSystem.isDirectory(optRoot))
						{
							backend.Mods.onlineModCacheRoot = optRoot;
							backend.Mods.onlineStrictCacheOnly = true;
						}
					}
				}
				// enforce the exact same manifest scope on host/Song provider in song stream mode
				// so host always sees & hears the exact same files as guests
				if (syncMode == 'song' && currentManifest != null && currentManifest.length > 0)
					backend.Mods.onlineManifestAllowed = buildOnlineManifestAllowMap(currentManifest);
			}
			else if (isPassive)
			{
				var cacheRoot = OnlineModSync.getGuestTargetRoot(modFolder, true) + '/';
				var permRoot = mobile.StorageUtil.getModsDirectory() + modFolder + '/';
				if (sys.FileSystem.exists(cacheRoot) && hasSongInRoot(cacheRoot, songPath, songTitleStr))
				{
					backend.Mods.onlineModCacheRoot = cacheRoot;
					backend.Mods.onlineStrictCacheOnly = true;
				}
				else if (sys.FileSystem.exists(permRoot) && hasSongInRoot(permRoot, songPath, songTitleStr))
				{
					backend.Mods.onlineModCacheRoot = '';
					backend.Mods.onlineStrictCacheOnly = false;
				}
			}
			else if (!isProvider)
			{
				var cacheRoot = OnlineModSync.getGuestTargetRoot(modFolder, true) + '/';
				var permRoot = mobile.StorageUtil.getModsDirectory() + modFolder + '/';
				var permHasSong = sys.FileSystem.exists(permRoot) && hasSongInRoot(permRoot, songPath, songTitleStr);
				if (matchStrictCache && sys.FileSystem.exists(cacheRoot))
				{
					backend.Mods.onlineModCacheRoot = cacheRoot;
					// always isolate verified mismatch matches so different local ports or global mods never mix
					backend.Mods.onlineStrictCacheOnly = true;
				}
				else if (!permHasSong && sys.FileSystem.exists(cacheRoot) && hasSongInRoot(cacheRoot, songPath, songTitleStr))
				{
					// online-synced mods live isolated in modsCache/<mod>/ without touching mods/
					backend.Mods.onlineModCacheRoot = cacheRoot;
					backend.Mods.onlineStrictCacheOnly = true;
				}
				if (syncMode == 'song' && currentManifest != null && currentManifest.length > 0)
					backend.Mods.onlineManifestAllowed = buildOnlineManifestAllowMap(currentManifest);
			}
			#end
		}

		#if MODS_ALLOWED
		backend.Mods.updatedOnState = false;
		// keep global Mods & root /mods/scripts disabled during all online matches (Fair play)
		backend.Mods.clearGlobalMods();
		backend.Mods.currentModDirectory = effectiveModFolder;
		#end

		var isCodename = (data.isCodename == true) || targetWeekName.startsWith('cne_');
		var isVSlice = (data.isVSlice == true) || baseOverlayModEarly.length > 0 || baseOverlayFromCache;
		#if sys
		if (!isBaseSong && effectiveModFolder.length > 0)
		{
			var diskModDir:String = mobile.StorageUtil.getModsDirectory() + effectiveModFolder;
			var probeDir:String = (backend.Mods.onlineModCacheRoot != null && backend.Mods.onlineModCacheRoot.length > 0 && backend.Mods.onlineStrictCacheOnly)
				? backend.Mods.onlineModCacheRoot
				: diskModDir;
			if (!isCodename && (backend.CNECompact.isCodenameDiskDir(probeDir) || (!backend.Mods.onlineStrictCacheOnly && probeDir != diskModDir && backend.CNECompact.isCodenameDiskDir(diskModDir))))
				isCodename = true;
			var hybridHasPsych:Bool = hasNativePsychChartInRoot(probeDir, songPath, diffStr, resolvedVtEarly)
				|| hasNativePsychChartInRoot(probeDir, songTitleStr, diffStr, resolvedVtEarly)
				|| (!backend.Mods.onlineStrictCacheOnly && probeDir != diskModDir && (hasNativePsychChartInRoot(diskModDir, songPath, diffStr, resolvedVtEarly) || hasNativePsychChartInRoot(diskModDir, songTitleStr, diffStr, resolvedVtEarly)));
			if (hybridHasPsych && baseOverlayModEarly.length == 0 && !baseOverlayFromCache)
				isVSlice = false;
			if (!isCodename && !isVSlice && !hybridHasPsych && (backend.VSliceModCompat.isVSliceDiskDir(probeDir) || (!backend.Mods.onlineStrictCacheOnly && probeDir != diskModDir && backend.VSliceModCompat.isVSliceDiskDir(diskModDir))))
				isVSlice = true;
		}
		#end
		var passiveSyncStillBusy:Bool = #if sys (isPassive && !isBaseSong && (OnlineModSync.isAnyTransferActive() || OnlineP2PTransfer.hasActiveSession())) #else false #end;
		if (isPassive && (passiveSyncStillBusy || !checkLocalModSongExists(effectiveModFolder, songPath, diffStr, isBaseSong, songTitleStr)))
		{
			inMatch = false;
			backend.Mods.onlineModCacheRoot = '';
			backend.Mods.onlineStrictCacheOnly = false; backend.Mods.onlineManifestAllowed = null;
			backend.VSliceModCompat.onlineForceActive = false; backend.CNECompact.onlineForceActive = false;
			restoreMatchShadersOverride();
			#if sys
			if (!_passiveSyncUnavailable && !isBaseSong && effectiveModFolder.length > 0)
			{
				_pendingPassiveMatchData = data;
				_pendingPassiveMatchAt = Sys.time();
				return;
			}
			#end
			pushLocalSystemChat('Match playing "$songTitleStr" — mod not cached locally (live chat & updates remain active).');
			return;
		}

		backend.CNECompact.onlineForceActive = isCodename;
		backend.VSliceModCompat.onlineForceActive = (!isCodename && isVSlice);
		if (backend.VSliceModCompat.isActive())
			backend.VSliceModCompat.resetRuntimeCaches();
		if (isCodename)
			backend.CNECompact.clearMissingCaches();

		if (isCodename)
		{
			var cneChart:backend.CNECompact.CneChartData = null;
			var cneErr:Dynamic = null;
			try
			{
				cneChart = backend.CNECompact.loadChartForPlay(effectiveModFolder, songTitleStr, diffStr);
				if ((cneChart == null || cneChart.strumLines == null || cneChart.strumLines.length == 0) && songPath != songTitleStr)
					cneChart = backend.CNECompact.loadChartForPlay(effectiveModFolder, songPath, diffStr);
			}
			catch (e:Dynamic)
			{
				cneErr = e;
				trace('[OnlineManager] Codename chart load error: $e');
				cneChart = null;
			}
			if (cneChart == null || cneChart.strumLines == null || cneChart.strumLines.length == 0)
			{
				if (cneErr == null && backend.CNECompact.CneChart.lastLoadError != null)
					cneErr = backend.CNECompact.CneChart.lastLoadError;
				var rep:String = isPassive ? null : buildMatchErrorReport(
					'Failed to load Codename chart "$songTitleStr" ($songPath) [$diffStr] (mod files missing or corrupted).',
					songTitleStr, songPath, diffStr, effectiveModFolder, syncMode, streamOpt, true, false, cneErr
				);
				inMatch = false;
				backend.Mods.onlineModCacheRoot = '';
				backend.Mods.onlineStrictCacheOnly = false; backend.Mods.onlineManifestAllowed = null;
				backend.VSliceModCompat.onlineForceActive = false; backend.CNECompact.onlineForceActive = false;
				restoreMatchShadersOverride();
				if (isPassive)
				{
					pushLocalSystemChat('Match playing "$songTitleStr" — chart unavailable locally (live updates & chat active).');
					return;
				}
				reportDetailedError('Failed to Load Codename Chart', rep);
				if (isHost()) sendReturnLobby();
				else sendJson({t: 'playerLoadFailed', reason: 'cne_chart_load_failed'});
				return;
			}

			backend.CNECompact.opponentMode = !playsAsBF();
			backend.CNECompact.coopMode = false;
			backend.CNECompact.loadLoadedChart(cneChart, effectiveModFolder, diffStr);
			_bufferedStartSong = null;
			if (FlxG.sound.music != null) FlxG.sound.music.stop();
			states.LoadingState.prepareToCodenameSong();
			states.LoadingState.loadAndSwitchState(new states.PlayState(), true, true);
			return;
		}

		#if sys
		var _launchT0 = Sys.time();
		#end
		if (effectiveModFolder.length > 0)
			backend.WeekData.reloadWeekFiles(false, effectiveModFolder);
		else if (!(isBaseSong && backend.WeekData.weeksList.length > 0))
			backend.WeekData.reloadWeekFiles(false, '');
		backend.Difficulty.list = diffList.copy();
		var diffIdx = 0;
		for (i in 0...diffList.length)
		{
			if (diffList[i].toLowerCase() == diffStr.toLowerCase())
			{
				diffIdx = i;
				break;
			}
		}

		var weekIdx = 0;
		if (targetWeekName.length > 0)
		{
			for (i in 0...backend.WeekData.weeksList.length)
			{
				var wk = backend.WeekData.weeksLoaded.get(backend.WeekData.weeksList[i]);
				if (wk != null && wk.fileName == targetWeekName && wk.folder == effectiveModFolder)
				{
					weekIdx = i;
					break;
				}
			}
		}

		states.PlayState.isStoryMode = false;
		states.PlayState.storyWeek = weekIdx;
		states.PlayState.storyDifficulty = diffIdx;
		states.PlayState.chartingMode = false;

		var resolvedVt:String = resolvedVtEarly;
		backend.VSliceModCompat.activeVoiceTrack = resolvedVt;
		backend.VSliceModCompat.activeVoiceTrackOverlayMod = (isBaseSong && resolvedVt.length > 0) ? baseOverlayModEarly : '';

		var formattedChart = backend.Highscore.formatSong(songPath, diffIdx);
		var loadErr:Dynamic = null;
		try
		{
			backend.Song.loadFromJson(formattedChart, songPath);
		}
		catch (e:Dynamic)
		{
			loadErr = e;
			try
			{
				backend.Song.loadFromJson(songPath, songPath);
			}
			catch (e2:Dynamic)
			{
				loadErr = e2;
				states.PlayState.SONG = null;
			}
		}

		// secondary V-Slice fallback if chart wasn't found under default difficulty formatting
		if (states.PlayState.SONG == null && backend.VSliceModCompat.isActive())
		{
			try
			{
				var vsSlug = backend.VSliceModCompat.resolveSongSlug(songTitleStr);
				if (vsSlug == null || vsSlug.length == 0) vsSlug = backend.VSliceModCompat.resolveSongSlug(songPath);
				if (vsSlug != null && vsSlug.length > 0)
				{
					var vsChartName = backend.Highscore.formatSong(vsSlug, diffIdx);
					backend.Song.loadFromJson(vsChartName, vsSlug);
				}
			}
			catch (e3:Dynamic)
			{
				loadErr = e3;
			}
		}

		if (states.PlayState.SONG == null)
		{
			var rep:String = isPassive ? null : buildMatchErrorReport(
				'Failed to load chart "$songPath" [$diffStr] (mod files missing or corrupted).',
				songTitleStr, songPath, diffStr, effectiveModFolder, syncMode, streamOpt, false, isVSlice, loadErr
			);
			inMatch = false;
			backend.Mods.onlineModCacheRoot = '';
			backend.Mods.onlineStrictCacheOnly = false; backend.Mods.onlineManifestAllowed = null;
			backend.VSliceModCompat.onlineForceActive = false; backend.CNECompact.onlineForceActive = false;
			restoreMatchShadersOverride();
			if (isPassive)
			{
				pushLocalSystemChat('Match playing "$songTitleStr" — chart unavailable locally (live updates & chat active).');
				return;
			}
			reportDetailedError('Failed to Load Song Chart', rep);
			if (isHost()) sendReturnLobby();
			else sendJson({t: 'playerLoadFailed', reason: 'chart_load_failed'});
			return;
		}

		var lateElapsedMs:Int = (data.lateJoinElapsedMs != null) ? Std.int(Math.max(0, Std.int(data.lateJoinElapsedMs))) : 0;
		_bufferedStartSong = (isPassive && lateElapsedMs > 1200)
			? {t: 'startSong', forced: true, startDelayMs: 60, lateSeekMs: lateElapsedMs}
			: null;
		#if sys
		OnlineModSync.cancelPrewarm();
		// drain any lobby async preview decode thread before LoadingState starts its own native decoders & asset cleanup
		OnlineCharPreviewUtil.waitIdleDecode();
		var _launchDtMs = Std.int(Math.round((Sys.time() - _launchT0) * 1000.0));
		OnlineModSync.addTechLog('PERF', 'launchPlayState($songPath, mod="$effectiveModFolder", base=$isBaseSong) prep ${_launchDtMs}ms');
		#end
		if (FlxG.sound.music != null) FlxG.sound.music.stop();
		// use async preload LoadingState so large mods never freeze the game when starting an online match
		states.LoadingState.prepareToSong(true);
		states.LoadingState.loadAndSwitchState(new states.PlayState(), true, true);
	}

	static function hasSongInRoot(root:String, songPath:String, ?songTitle:String = ''):Bool
	{
		#if sys
		if (root == null || root.length == 0) return false;
		var normRoot = root.endsWith('/') ? root : (root + '/');
		if (!sys.FileSystem.exists(normRoot) || !sys.FileSystem.isDirectory(normRoot)) return false;
		var slug = backend.Paths.formatToSongPath(songPath);
		var altSlug = (songTitle != null && songTitle.length > 0) ? backend.Paths.formatToSongPath(songTitle) : slug;
		var targets:Array<String> = [];
		if (slug != null && slug.length > 0) targets.push(slug);
		if (altSlug != null && altSlug.length > 0 && altSlug != slug) targets.push(altSlug);
		var prefixes = ['data/', 'songs/', 'shared/data/', 'assets/data/', 'assets/songs/'];
		for (s in targets)
		{
			for (pre in prefixes)
			{
				if (sys.FileSystem.exists(normRoot + pre + s))
					return true;
			}
		}
		// case-insensitive directory check for Android / Codename / V-Slice song folder names
		for (dirSub in ['data', 'songs', 'assets/data', 'assets/songs'])
		{
			var dPath = normRoot + dirSub;
			if (!sys.FileSystem.exists(dPath) || !sys.FileSystem.isDirectory(dPath)) continue;
			try
			{
				for (entry in sys.FileSystem.readDirectory(dPath))
				{
					var eSlug = backend.Paths.formatToSongPath(entry);
					for (s in targets)
					{
						if (eSlug == s || entry.toLowerCase() == s.toLowerCase())
							return true;
					}
				}
			}
			catch (_:Dynamic) {}
		}
		#end
		return false;
	}

	static function checkLocalModSongExists(modFolder:String, songPath:String, diff:String, isBase:Bool, ?songTitle:String = ''):Bool
	{
		if (isBase || modFolder == null || modFolder.trim().length == 0)
			return checkLocalBaseSongExists(songPath, diff);
		#if sys
		var root:String = (backend.Mods.onlineModCacheRoot != null && backend.Mods.onlineModCacheRoot.length > 0)
			? backend.Mods.onlineModCacheRoot
			: (mobile.StorageUtil.getModsDirectory() + modFolder + '/');
		if (hasSongInRoot(root, songPath, songTitle)) return true;
		if (!backend.Mods.onlineStrictCacheOnly && backend.Mods.onlineModCacheRoot != null && backend.Mods.onlineModCacheRoot.length > 0)
		{
			var permRoot = mobile.StorageUtil.getModsDirectory() + modFolder + '/';
			if (hasSongInRoot(permRoot, songPath, songTitle)) return true;
		}
		#end
		return false;
	}

	static function checkLocalBaseSongExists(songPath:String, diff:String, ?voiceTrack:String = '', ?songTitle:String = ''):Bool
	{
		var slug = backend.Paths.formatToSongPath(songPath);
		var dSlug = (diff != null) ? backend.Paths.formatToSongPath(diff) : '';
		var diffSuffix = (dSlug.length > 0 && dSlug != 'normal') ? ('-' + dSlug) : '';
		var isErectDiff = (dSlug == 'erect' || dSlug == 'nightmare');

		var hasChart:Bool = isErectDiff
			? backend.Paths.anyExists('assets/shared/data/$slug/$slug$diffSuffix.json')
			: (backend.Paths.anyExists('assets/shared/data/$slug/$slug$diffSuffix.json')
				|| backend.Paths.anyExists('assets/shared/data/$slug/$slug.json'));
		if (!hasChart) return false;

		var hasAudio:Bool = isErectDiff
			? (backend.Paths.anyExists('assets/songs/$slug/Inst-erect.ogg') || backend.Paths.anyExists('assets/songs/$slug/Inst.ogg'))
			: backend.Paths.anyExists('assets/songs/$slug/Inst.ogg');
		if (!hasAudio) return false;

		var vt:String = (voiceTrack != null) ? voiceTrack.trim().toLowerCase() : '';
		if (vt.length > 0 && vt != 'default')
		{
			// built-in base mix chart (e.g. lit-up-bf-hard.json, pico mix)
			if (backend.Paths.anyExists('assets/shared/data/$slug/$slug-$vt$diffSuffix.json')
				|| backend.Paths.anyExists('assets/shared/data/$slug/$slug-$vt.json'))
				return true;
			// installed local V-Slice overlay mod providing this mix (e.g. sky mix in SKYREBORN)
			#if (sys && MODS_ALLOWED)
			var titleCand:String = (songTitle != null && songTitle.trim().length > 0) ? songTitle : songPath;
			var localOv:String = backend.VSliceModCompat.resolveVoiceTrackOverlayMod('', titleCand, vt);
			if (localOv.length == 0 && titleCand != songPath)
				localOv = backend.VSliceModCompat.resolveVoiceTrackOverlayMod('', songPath, vt);
			if (localOv.length > 0) return true;
			#end
			return false;
		}
		return true;
	}

	static function updateServerStatsFromMsg(msg:Dynamic)
	{
		if (msg == null) return;
		var changed = false;
		if (msg.onlineCount != null)
		{
			var nc = Std.int(Math.max(0, Std.int(msg.onlineCount)));
			if (nc != serverOnlineCount) { serverOnlineCount = nc; changed = true; }
		}
		if (msg.roomCount != null)
		{
			var rc = Std.int(Math.max(0, Std.int(msg.roomCount)));
			if (rc != serverRoomCount) { serverRoomCount = rc; changed = true; }
		}
		if (changed && onServerStatsUpdated != null)
			onServerStatsUpdated();
	}

	public static function logFreeze(tag:String, detail:String):Void
	{
		backend.DebugTrace.code(tag, detail);
		#if sys
		OnlineModSync.addTechLog('FREEZE', tag + ' ' + detail, true);
		#end
	}

	static function handleTextMessage(raw:String)
	{
		var _pT0:Float = haxe.Timer.stamp();
		var msg:Dynamic = null;
		try { msg = Json.parse(raw); } catch (_:Dynamic) { return; }
		var _pT1:Float = haxe.Timer.stamp();
		handleDecodedMessage(msg);
		var _pT2:Float = haxe.Timer.stamp();
		var _mTot:Int = Math.round((_pT2 - _pT0) * 1000);
		if (_mTot >= 15)
		{
			var _mType:String = (msg != null && msg.t != null) ? Std.string(msg.t) : '?';
			logFreeze('ONL:MSG', 't=' + _mType + ' tot=' + _mTot + 'ms parse=' + Math.round((_pT1 - _pT0) * 1000) + ' handle=' + Math.round((_pT2 - _pT1) * 1000) + ' len=' + (raw != null ? raw.length : 0));
		}
	}

	static function handleDecodedMessage(msg:Dynamic)
	{
		if (msg == null || msg.t == null) return;

		var t = Std.string(msg.t);
		switch (t)
		{
			case 'welcome':
				connected = true;
				connecting = false;
				_autoRetryStep = 0;
				_failoverHopsThisAttempt = 0;
				_autoBlocked = false;
				myId = Std.string(msg.id);
				statusText = 'Connected';
				if (isLanMode)
				{
					_serverMaxManifestBytes = OnlineModSync.MAX_MANIFEST_TOTAL_BYTES;
					_serverMaxSingleFileBytes = OnlineModSync.MAX_SINGLE_FILE_BYTES;
				}
				else
				{
					var srvMaxTotal:Float = (msg.maxManifestBytes != null && Std.parseFloat(Std.string(msg.maxManifestBytes)) > 0)
						? Std.parseFloat(Std.string(msg.maxManifestBytes)) : (256.0 * 1024.0 * 1024.0);
					var srvMaxSingle:Int = (msg.maxSingleFileBytes != null && Std.int(msg.maxSingleFileBytes) > 0)
						? Std.int(msg.maxSingleFileBytes) : (64 * 1024 * 1024);
					_serverMaxManifestBytes = Math.min(OnlineModSync.MAX_MANIFEST_TOTAL_BYTES, srvMaxTotal);
					_serverMaxSingleFileBytes = Std.int(Math.min(OnlineModSync.MAX_SINGLE_FILE_BYTES, srvMaxSingle));
				}
				_clockSamples = [];
				_serverClockOffsetMs = 0.0;
				_hasServerClockSync = false;
				_pingTimer = 0;
				requestClockSyncBurst(3);
				applyServerNetPolicy(msg);
				updateServerStatsFromMsg(msg);
				if (!isLanMode)
				{
					if (msg.account != null)
					{
						account = cast msg.account;
						if (account.username != null && account.username.length > 0)
						{
							setSavedAuth(null, account.username);
							backend.ClientPrefs.saveSettings();
						}
						var vcAcc:Int = (account.voiceConsent != null) ? Std.int(account.voiceConsent) : 0;
						OnlineVoiceChat.syncAccountConsent(true, vcAcc);
						if (onAccountUpdated != null) onAccountUpdated();
					}
					else if (msg.authExpired == true)
					{
						account = null;
						// only clear persisted auth token if primary official server or user's custom server rejected it
						if (hasCustomServerUrl() || (_activeServerIdx == 0 && getServerUrl() == DEFAULT_SERVER_URL))
						{
							clearSavedAuth();
							backend.ClientPrefs.saveSettings();
						}
						OnlineVoiceChat.syncAccountConsent(false, 0);
						if (onAccountUpdated != null) onAccountUpdated();
					}
					else
					{
						OnlineVoiceChat.syncAccountConsent(false, 0);
					}
				}
				else
				{
					OnlineVoiceChat.syncAccountConsent(false, 0);
				}
				if (onConnectedChanged != null) onConnectedChanged(true);
				if (_pendingConnectAction != null)
				{
					var fn = _pendingConnectAction;
					_pendingConnectAction = null;
					fn();
				}

			case 'resetCodeResult':
				var rcOk:Bool = (msg.ok == true);
				var rcMsg:String = msg.message != null ? Std.string(msg.message) : (msg.error != null ? Std.string(msg.error) : '');
				if (onResetResult != null)
					onResetResult(rcOk, rcOk ? 'codeSent' : 'error', rcMsg);

			case 'authResult':
				if (msg.ok == true)
				{
					var modeStr:String = msg.mode != null ? Std.string(msg.mode) : '';
					if (modeStr == 'logout')
					{
						account = null;
						friends = [];
						incomingRequests = [];
						outgoingRequests = [];
						pendingInvite = null;
						OnlineServerExt.resetSession(false);
						clearSavedAuth();
						backend.ClientPrefs.saveSettings();
						OnlineVoiceChat.syncAccountConsent(false, 0);
					}
					else
					{
						if (msg.account != null) account = cast msg.account;
						var tok:String = msg.token != null ? Std.string(msg.token) : '';
						setSavedAuth(tok.length > 0 ? tok : null, (account != null && account.username != null) ? account.username : null);
						backend.ClientPrefs.saveSettings();
						if (account != null)
						{
							var vcLogin:Int = (account.voiceConsent != null) ? Std.int(account.voiceConsent) : 0;
							OnlineVoiceChat.syncAccountConsent(true, vcLogin);
						}
					}
					if (modeStr == 'changePassword')
					{
						if (onPasswordChanged != null) onPasswordChanged();
					}
					else if (modeStr == 'setEmail')
					{
						if (onEmailResult != null)
							onEmailResult(true, (account != null && account.hasEmail == true) ? ('Recovery email saved: ' + account.emailMasked) : 'Recovery email removed.');
						if (onAccountUpdated != null) onAccountUpdated();
					}
					else if (modeStr == 'resetPassword')
					{
						if (onResetResult != null) onResetResult(true, 'resetOk', 'Password reset! Signing you in...');
						if (onAccountUpdated != null) onAccountUpdated();
						if (onFriendsUpdated != null) onFriendsUpdated();
					}
					else
					{
						if (onAccountUpdated != null) onAccountUpdated();
						if (onFriendsUpdated != null) onFriendsUpdated();
						if (modeStr == 'logout') OnlineServerExt.resetSession(true);
					}
				}
				else
				{
					var errMode:String = msg.mode != null ? Std.string(msg.mode) : '';
					var errStr:String = msg.error != null ? Std.string(msg.error) : 'Authentication failed.';
					if (errMode == 'setEmail')
					{
						if (onEmailResult != null) onEmailResult(false, errStr);
						return;
					}
					if (errMode == 'resetPassword')
					{
						if (onResetResult != null) onResetResult(false, 'error', errStr);
						return;
					}
					var isBan = (msg.banned == true);
					var isDeleted = (msg.mode == 'deleted');
					if (msg.mode == 'token' || isBan || isDeleted)
					{
						account = null;
						OnlineServerExt.resetSession(false);
						setSavedAuth('', isDeleted ? '' : null);
						if (isDeleted)
						{
							friends = [];
							incomingRequests = [];
							outgoingRequests = [];
							pendingInvite = null;
						}
						if (isBan)
						{
							setSavedAuth('', '');
							_autoBlocked = true;
							lastBanNotice = errStr;
						}
						backend.ClientPrefs.saveSettings();
						if (onAccountUpdated != null) onAccountUpdated();
						if (isDeleted && onFriendsUpdated != null) onFriendsUpdated();
						OnlineServerExt.resetSession(true);
						if (isDeleted)
							OnlineGlobalBanner.show(errStr, true);
					}
					if (onAuthError != null) onAuthError(errStr);
					else if (!quietMode && onErrorMessage != null) onErrorMessage(errStr);
				}

			case 'userProfile':
				var profOk = (msg.ok == true);
				var profObj:OnlineUserProfile = profOk && msg.profile != null ? cast msg.profile : null;
				var profErr:String = msg.error != null ? Std.string(msg.error) : '';
				if (onUserProfileLoaded != null) onUserProfileLoaded(profOk, profObj, profErr);

			case 'avatarResult':
				var avOk = (msg.ok == true);
				var avStatus:String = msg.status != null ? Std.string(msg.status) : '';
				var avMsg:String = msg.message != null ? Std.string(msg.message) : (msg.error != null ? Std.string(msg.error) : '');
				if (msg.account != null)
				{
					account = cast msg.account;
					if (avStatus == 'approved' || avStatus == 'rejected' || avStatus == 'removed')
						OnlineAvatarManager.clearLocalPreview();
					OnlineAvatarManager.version++;
					if (onAccountUpdated != null) onAccountUpdated();
				}
				if (avStatus == 'approved' || avStatus == 'rejected')
				{
					if (avMsg.length > 0)
						OnlineGlobalBanner.show(avMsg, avStatus == 'rejected');
				}
				if (onAvatarResult != null) onAvatarResult(avOk, avStatus, avMsg);

			case 'reportResult':
				var repOk = (msg.ok == true);
				var repKind:String = msg.kind != null ? Std.string(msg.kind) : '';
				var repMsg:String = msg.message != null ? Std.string(msg.message) : '';
				if (repKind == 'bug') _bugReportCompletedSeq = _bugReportSeq;
				if (onReportResult != null) onReportResult(repOk, repKind, repMsg);

			case 'friendsState':
				if (msg.account != null)
				{
					account = cast msg.account;
					if (onAccountUpdated != null) onAccountUpdated();
				}
				friends = [];
				friendsUpdatedAt = haxe.Timer.stamp();
				if (Std.isOfType(msg.friends, Array))
				{
					for (f in (cast msg.friends : Array<Dynamic>)) friends.push(cast f);
				}
				incomingRequests = [];
				if (Std.isOfType(msg.incoming, Array))
				{
					for (r in (cast msg.incoming : Array<Dynamic>)) incomingRequests.push(cast r);
				}
				outgoingRequests = [];
				if (Std.isOfType(msg.outgoing, Array))
				{
					for (r in (cast msg.outgoing : Array<Dynamic>)) outgoingRequests.push(cast r);
				}
				if (onFriendsUpdated != null) onFriendsUpdated();

			case 'friendNotice':
				var okNotice = (msg.ok == true);
				var noticeMsg:String = msg.message != null ? Std.string(msg.message) : '';
				if (onFriendNotice != null) onFriendNotice(okNotice, noticeMsg);
				else if (!okNotice && onErrorMessage != null && noticeMsg.length > 0) onErrorMessage(noticeMsg);

			case 'roomInvite':
				var inv:OnlineRoomInvite = {
					from: msg.from != null ? Std.string(msg.from) : 'Friend',
					roomId: msg.roomId != null ? Std.string(msg.roomId) : '',
					roomName: msg.roomName != null ? Std.string(msg.roomName) : '',
					password: msg.password != null ? Std.string(msg.password) : '',
					song: msg.song != null ? Std.string(msg.song) : '',
					diff: msg.diff != null ? Std.string(msg.diff) : ''
				};
				if (inv.roomId.length > 0 && !areInvitesSilenced() && !inMatch && room == null)
				{
					pendingInvite = inv;
					if (onRoomInviteReceived != null) onRoomInviteReceived(inv);
				}

			case 'serverStats':
				updateServerStatsFromMsg(msg);

			case 'pong':
				var nowMs:Float = localMonotonicMs();
				var sentMs:Float = parseFloatField(msg.clientTs, _pingSentAt > 0 ? (_pingSentAt * 1000.0) : -1.0);
				var serverTs:Float = parseFloatField(msg.serverTs, -1.0);
				if (sentMs > 0)
				{
					var rtt:Float = nowMs - sentMs;
					if (rtt >= 0.5 && rtt < 5000.0)
					{
						var curPing = Std.int(Math.max(1, Math.round(rtt)));
						pingMs = (_clockSamples.length == 0) ? curPing : Std.int(Math.round(pingMs * 0.45 + curPing * 0.55));
						if (serverTs > 1000000000000.0)
						{
							var sampleOffset:Float = (serverTs + rtt * 0.5) - nowMs;
							_clockSamples.push({rtt: rtt, offset: sampleOffset, at: nowMs});
							while (_clockSamples.length > 10) _clockSamples.shift();
							var fresh = _clockSamples.filter(function(s) return (nowMs - s.at) < 90000.0);
							if (fresh.length > 0) _clockSamples = fresh;

							// NTP clock filter: average lowest-RTT samples (rejects download/frame-hitch spikes)
							var sorted = _clockSamples.copy();
							sorted.sort(function(a, b) return a.rtt < b.rtt ? -1 : (a.rtt > b.rtt ? 1 : 0));
							var take = Std.int(Math.min(3, sorted.length));
							var sumOff = 0.0;
							for (i in 0...take) sumOff += sorted[i].offset;
							_serverClockOffsetMs = sumOff / take;
							_hasServerClockSync = true;
						}
					}
				}
				updateServerStatsFromMsg(msg);
				if (onRoomUpdated != null && room != null) onRoomUpdated();

			case 'pingUpdate':
				if (room != null && room.members != null)
				{
					var targetId = Std.string(msg.id);
					for (m in room.members)
					{
						if (m.id == targetId)
						{
							m.ping = Std.int(msg.ping);
							break;
						}
					}
					if (onRoomUpdated != null) onRoomUpdated();
				}

			case 'roomList':
				updateServerStatsFromMsg(msg);
				publicRooms = [];
				if (Std.isOfType(msg.rooms, Array))
				{
					for (r in (cast msg.rooms : Array<Dynamic>)) publicRooms.push(cast r);
				}
				if (onRoomListUpdated != null) onRoomListUpdated(publicRooms);

			case 'roomJoined':
				_lastJoinRequest = null;
				FlxG.autoPause = false;
				requestClockSyncBurst(3);
				applyServerNetPolicy(msg);
				OnlineVoiceChat.syncServerVoiceFlag();
				if (room != null)
				{
					_pendingRoomJoinedNotify = false;
					var _rj0:Float = haxe.Timer.stamp();
					if (onRoomJoined != null) onRoomJoined();
					var _rjDt:Int = Math.round((haxe.Timer.stamp() - _rj0) * 1000);
					if (_rjDt >= 15) logFreeze('ONL:ROOM_JOINED_CB', 'dt=' + _rjDt + 'ms');
				}
				else
				{
					// defer switching to OnlineRoomState until roomState arrives (usually next frame/packet)
					// so OnlineRoomState.create never sees room == null and bounces back to OnlineMenuState
					_pendingRoomJoinedNotify = true;
				}

			case 'leftRoom':
				#if sys
				if (inMatch) OnlineModSync.addTechLog('NET', 'Match reset: leftRoom');
				#end
				room = null;
				inMatch = false;
				pendingModPrompt = null;
				_lastCancelledPrompt = null;
				_pendingRoomJoinedNotify = false;
				clearPeerSkinState();
				backend.Mods.onlineModCacheRoot = '';
				backend.Mods.onlineStrictCacheOnly = false; backend.Mods.onlineManifestAllowed = null;
				backend.VSliceModCompat.onlineForceActive = false; backend.CNECompact.onlineForceActive = false;
				restoreMatchShadersOverride();
				FlxG.autoPause = backend.ClientPrefs.data.autoPause;
				if (onLeftRoom != null) onLeftRoom('');

			case 'globalNotice':
				var gnMsg:String = (msg.message != null) ? Std.string(msg.message).trim() : '';
				var gnUrgent:Bool = (msg.kind != null && Std.string(msg.kind) == 'warn');
				if (gnMsg.length > 0)
				{
					// Do not show server-wide announcements while playing solo
					var inSoloPlay:Bool = (FlxG.state != null && Std.isOfType(FlxG.state, states.PlayState) && !isInMatch());
					if (!inSoloPlay)
						OnlineGlobalBanner.show(gnMsg, gnUrgent);
					if (room != null)
						pushLocalSystemChat(gnMsg);
				}

			case 'suggestionsSync':
				if (msg.suggestions != null && Std.isOfType(msg.suggestions, Array))
				{
					var arr:Array<Dynamic> = cast msg.suggestions;
					for (item in arr) enqueueSuggestionDynamic(item);
				}

			case 'suggestionPrompt':
				if (msg.suggestion != null)
					enqueueSuggestionDynamic(msg.suggestion);

			case 'suggestionReplyAck':
				var ackOk = (msg.ok == true);
				var ackId:String = (msg.suggestionId != null) ? Std.string(msg.suggestionId) : '';
				var ackErr:String = (msg.error != null) ? Std.string(msg.error) : '';
				if (ackOk && ackId.length > 0)
				{
					backend.ClientPrefs.markSuggestionAnswered(ackId);
					removePendingSuggestion(ackId);
				}
				var cb = _suggestionReplyCb;
				_suggestionReplyCb = null;
				if (cb != null) cb(ackOk, ackErr);

			case 'serverUpdate':
				var latestV:String = (msg.latestVersion != null) ? Std.string(msg.latestVersion).trim() : '';
				var isInOnlineUi:Bool = (FlxG.state != null) && (
					Std.isOfType(FlxG.state, online.states.OnlineMenuState)
					|| Std.isOfType(FlxG.state, online.states.OnlineRoomState)
					|| Std.isOfType(FlxG.state, online.states.OnlineResultsState)
				);
				var isActivelyInOnline:Bool = isInOnlineUi || inMatch || room != null;
				if (!isActivelyInOnline)
				{
					// player is in singleplayer / Freeplay / Story / main menu with only a background account socket
					// never kick them out of their song or hijack their state to OnlineMenuState
					pendingServerUpdateVersion = (latestV.length > 0) ? latestV : 'latest';
					return;
				}
				var isMidSong = (msg.inGame == true) || inMatch;
				if (isMidSong)
				{
					// mid-song: never interrupt gameplay notify HUD subtly; server will close after the song
					if (onServerUpdate != null) onServerUpdate(latestV, true);
				}
				else
				{
					#if sys
			OnlineModSync.addTechLog('ROOM', 'Server update closing room (latestV=$latestV)', false);
			_p2pRetryCount = 0;
			_guestRetryAttempts = 0;
			_p2pRetryEpoch++;
			_guestRetryEpoch++;
			_lastGuestDiffMeta = null;
			resetSyncWatchdogState();
			OnlineVoiceChat.shutdown();
			OnlineModSync.cancelAll();
			OnlineP2PTransfer.cancelAll();
			clearCloudDropQueue();
			#end
					room = null;
					inMatch = false;
					pendingModPrompt = null;
					currentManifest = [];
					liveScores.clear();
					backend.Mods.onlineModCacheRoot = '';
					backend.Mods.onlineStrictCacheOnly = false; backend.Mods.onlineManifestAllowed = null;
					backend.VSliceModCompat.onlineForceActive = false; backend.CNECompact.onlineForceActive = false;
					restoreMatchShadersOverride();
					FlxG.autoPause = backend.ClientPrefs.data.autoPause;
					pendingServerUpdateVersion = (latestV.length > 0) ? latestV : 'latest';
					if (onServerUpdate != null)
					{
						onServerUpdate(pendingServerUpdateVersion, false);
					}
					else if (isInOnlineUi)
					{
						Paths.playMenuMusic();
						backend.MusicBeatState.switchState(new online.states.OnlineMenuState(''));
					}
				}

			case 'kicked':
				var wasInMatch = inMatch;
				#if sys
			OnlineModSync.addTechLog('ROOM', 'Kicked from room (wasInMatch=$wasInMatch)', true);
			_p2pRetryCount = 0;
			_guestRetryAttempts = 0;
			_p2pRetryEpoch++;
			_guestRetryEpoch++;
			_lastGuestDiffMeta = null;
			resetSyncWatchdogState();
			OnlineVoiceChat.shutdown();
			OnlineModSync.cancelAll();
			OnlineP2PTransfer.cancelAll();
			clearCloudDropQueue();
			#end
				room = null;
				inMatch = false;
				pendingModPrompt = null;
				_lastCancelledPrompt = null;
				_pendingRoomJoinedNotify = false;
				clearPeerSkinState();
				currentManifest = [];
				liveScores.clear();
				backend.Mods.onlineModCacheRoot = '';
				backend.Mods.onlineStrictCacheOnly = false; backend.Mods.onlineManifestAllowed = null;
				backend.VSliceModCompat.onlineForceActive = false; backend.CNECompact.onlineForceActive = false;
				restoreMatchShadersOverride();
				FlxG.autoPause = backend.ClientPrefs.data.autoPause;
				var kickReason = (msg.reason != null && Std.string(msg.reason).trim().length > 0)
					? Std.string(msg.reason)
					: 'You were kicked from the room by the Host.';
				if (msg.roomClosed == true)
					OnlineGlobalBanner.show(kickReason, true);
				if (wasInMatch && onReturnLobby != null)
					onReturnLobby(kickReason);
				else if (onLeftRoom != null)
					onLeftRoom(kickReason);
				else
				{
					Paths.playMenuMusic();
					backend.MusicBeatState.switchState(new online.states.OnlineMenuState(kickReason));
				}

			case 'roomState':
				if (msg.room != null)
				{
					isSelectingSong = false;
					room = cast msg.room;
					populateRoomDisplayNames(room);
					// preserve optimistic local team flip against stale in-flight roomState broadcasts
					if (_swapSidePendingUntil > 0.0)
					{
						var nowS:Float = haxe.Timer.stamp();
						var meRoom = getLocalPlayer();
						if (nowS >= _swapSidePendingUntil || meRoom == null || meRoom.isSpectator || getRoomSideMode(room) != 'auto')
						{
							_swapSidePendingUntil = 0.0;
						}
						else if (meRoom.bfSide == _swapSideDesiredBf)
						{
							_swapSidePendingUntil = 0.0;
						}
						else
						{
							meRoom.bfSide = _swapSideDesiredBf;
						}
					}
					if (room.streamOptExtreme == null)
						room.streamOptExtreme = (room.streamOptimized == true && isSongProvider()) ? localStreamOptExtreme : false;
					else if (isSongProvider())
						localStreamOptExtreme = (room.streamOptimized == true && room.streamOptExtreme == true);
					// and hydrate authoritative server-stored lobby offsets so returning peers never drift out of sync
					var curSongId:String = (room.song != null && room.song.trim().length > 0)
						? '${room.modFolder}::${room.songPath}::${room.song}::${room.isBaseSong ? 1 : 0}' : '';
					if (_lastRoomSongIdentity.length > 0 && curSongId != _lastRoomSongIdentity)
					{
						clearLobbyCharOffsets();
						_lastSyncedSkinsKey = '';
					}
					_lastRoomSongIdentity = curSongId;
					if (room.members != null)
					{
						for (m in room.members)
						{
							if (m == null || m.id == null || m.id.length == 0) continue;
							if (m.lobbyOx != null && m.lobbyOy != null)
							{
								var cx = Math.max(-420, Math.min(420, m.lobbyOx));
								var cy = Math.max(-240, Math.min(240, m.lobbyOy));
								var prevOff = lobbyCharOffsets.get(m.id);
								if (m.id != myId || prevOff == null)
								{
									lobbyCharOffsets.set(m.id, {ox: cx, oy: cy});
									if (onLobbyMove != null && m.id != myId
										&& (prevOff == null || Math.abs(prevOff.ox - cx) > 0.5 || Math.abs(prevOff.oy - cy) > 0.5))
									{
										onLobbyMove(m.id, cx, cy);
									}
								}
							}
						}
					}
					#if sys
					if (room != null && room.allowSkins && !inMatch)
						publishOwnPeerSkinIfNeeded(false);
					sendClientPresenceFlags(false);
					if (isSongProvider() && !inMatch && !isSelectingSong && room.allowSkins && curSongId.length > 0 && !hasActiveRoomTransfer() && room.members != null)
					{
						var rawSkinIds:Array<String> = [];
						for (m in room.members)
						{
							if (m == null || m.isSpectator || m.skin == null) continue;
							var sk = m.skin.trim();
							if (sk.length == 0 || OnlineCharPreviewUtil.isBaseVanillaCharacter(sk)) continue;
							if (rawSkinIds.indexOf(sk) < 0) rawSkinIds.push(sk);
						}
						rawSkinIds.sort(Reflect.compare);
						var skinsSig = curSongId + '||' + rawSkinIds.join(',');
						if (skinsSig != _lastSyncedSkinsKey && rawSkinIds.length > 0)
						{
							_lastSyncedSkinsKey = skinsSig;
							var myReqEpoch:Int = ++_skinResyncScheduledEpoch;
							var activeModSnap:String = room.isBaseSong ? '' : room.modFolder;
							var manSnapPaths:Array<String> = [];
							if (currentManifest != null)
							{
								for (me in currentManifest)
									if (me != null && me.p != null) manSnapPaths.push(me.p.toLowerCase());
							}
							sys.thread.Thread.create(function()
							{
								var needPublish = false;
								for (sk in rawSkinIds)
								{
									var sKey:String = OnlineCharPreviewUtil.sanitizeSkinKey(sk);
									if (sKey.length == 0) continue;
									var pref = '_online_skins/' + sKey + '/';
									var inMan = false;
									for (mp in manSnapPaths)
										if (mp.startsWith(pref)) { inMan = true; break; }
									if (!inMan)
									{
										var src = OnlineCharPreviewUtil.findSkinSourceAnywhere(sk, activeModSnap);
										if (src != null && src.kind != 'vanilla')
										{
											needPublish = true;
											break;
										}
									}
								}
								if (!needPublish) return;
								Sys.sleep(1.1);
								runOnMain(function()
								{
									if (myReqEpoch != _skinResyncScheduledEpoch || !connected || room == null || inMatch || isSelectingSong || !isSongProvider())
										return;
									if (hasActiveRoomTransfer())
									{
										_lastSyncedSkinsKey = '';
										return;
									}
									if (room.song == null || room.song.trim().length == 0) return;
									selectSong(
										room.song,
										(room.songPath != null && room.songPath.length > 0) ? room.songPath : room.song,
										room.diff,
										room.diffList,
										room.isBaseSong ? '' : room.modFolder,
										room.modTitle,
										room.weekName,
										room.syncMode,
										room.streamOptimized,
										room.isCodename,
										null,
										null,
										true
									);
								});
							});
						}
					}
					#end
					if (_pendingRoomJoinedNotify)
					{
						_pendingRoomJoinedNotify = false;
						if (onRoomJoined != null) onRoomJoined();
					}
					else if (onRoomUpdated != null)
					{
						onRoomUpdated();
					}
				}

			case 'chat':
				var chatFrom:String = msg.from != null ? Std.string(msg.from) : '';
				var chatName:String = msg.name != null ? Std.string(msg.name) : 'System';
				var chatSys = msg.system == true;
				var chatIsAcc:Null<Bool> = (msg.isAccount != null) ? (msg.isAccount == true) : null;
				var chatDisp:String = chatSys ? chatName : resolveDisplayName(chatFrom, chatName, chatIsAcc, msg.displayName != null ? Std.string(msg.displayName) : null);
				var entry:OnlineChatEntry = {
					from: chatFrom,
					name: chatName,
					displayName: chatDisp,
					isAccount: chatIsAcc,
					color: msg.color != null ? Std.string(msg.color) : '',
					text: msg.text != null ? Std.string(msg.text) : '',
					system: chatSys
				};
				chatLog.push(entry);
				if (chatLog.length > 60) chatLog.shift();
				if (onChatAdded != null) onChatAdded(entry);
				if (onInGameChatAdded != null) onInGameChatAdded(entry);

			case 'songManifest':
				handleIncomingManifest(msg);

			case 'modUploadStart':
				#if sys
				var tid = Std.string(msg.transferId);
				var modF = Std.string(msg.modFolder);
				var isSilent = (msg.silent == true);
				var isGuestSeed = (msg.isGuestSeed == true);
				var isSilentUpload = isSilent || isGuestSeed;
				if (isSilent) _silentHostTids.set(tid, true);
				if (isGuestSeed) _guestSeedTids.set(tid, true);
				var streamOpt = msg.streamOptimized == true;
				var streamExt:Bool = streamOpt && ((msg.streamOptExtreme != null) ? (msg.streamOptExtreme == true) : isStreamOptExtreme());
				var forceStore:Bool = (msg.forceStore == true);
				var dropReuse:Bool = (msg.dropReuse == true);
				var preferCacheSeed:Bool = isGuestSeed && ((Std.string(msg.syncMode) == 'song') || (_lastGuestDiffMeta != null && _lastGuestDiffMeta.isTemp));
				var files:Array<Int> = [];
				if (Std.isOfType(msg.files, Array))
				{
					for (v in (cast msg.files : Array<Dynamic>)) files.push(Std.int(v));
				}
				var launchUploadNow = function():Void
				{
					if (!connected || room == null)
					{
						if (isSilent) _silentHostTids.remove(tid);
						if (isGuestSeed) _guestSeedTids.remove(tid);
						return;
					}
					if (isLanMode)
					{
						OnlineModSync.startHostUpload(tid, modF, currentManifest, files, streamOpt, function(pkt:Bytes)
						{
							return ws != null && ws.sendBinary(pkt);
						}, function(doneTid:String, success:Bool)
						{
							if (isSilent) _silentHostTids.remove(doneTid);
							if (isGuestSeed) _guestSeedTids.remove(doneTid);
							if (success && connected)
								sendJson({t: 'modComplete', transferId: doneTid});
							else if (isGuestSeed && connected)
								sendJson({t: 'modSeedFallback', transferId: doneTid, reason: 'lan_seed_err'});
							if (!isSilentUpload && onRoomUpdated != null) onRoomUpdated();
						}, streamExt, false, false, isSilentUpload, isGuestSeed, preferCacheSeed);
						if (!isSilentUpload) OnlineModSync.setTransferTransport(tid, 'LAN');
					}
					else
					{
						// v2.7 zero-Render-Relay direct P2P transfer (LAN + multi-STUN + symmetric NAT + UPnP-IGD)
						var p2pStartT = Sys.time();
						var upBytesEst = 0;
						for (fi in files) if (fi >= 0 && fi < currentManifest.length) upBytesEst += currentManifest[fi].s;
						if (isGuestSeed)
							OnlineModSync.addTransferLog('[Swarm] Guest seed inicio ($tid): ${files.length} archivos (${OnlineModSync.formatBytes(upBytesEst)})');
						else if (!isSilent)
							OnlineModSync.addTransferLog('Host inicio envio ($tid): ${files.length} archivos (${OnlineModSync.formatBytes(upBytesEst)}) opt=$streamOpt');
						var localIps:Array<String> = [];
						try
						{
							for (iface in LanDiscovery.getLocalInterfaces(false))
							{
								if (iface != null && iface.ip != null && iface.ip.length > 0)
									localIps.push(iface.ip);
							}
						}
						catch (_:Dynamic) {}
						backend.DebugTrace.code('ONL:TX_START', 'tid=' + tid + ' mod=' + modF + ' files=' + files.length + ' bytes=' + upBytesEst + ' opt=' + streamOpt + ' seed=' + isGuestSeed + ' ips=' + localIps.length);

						var manifestSnap = currentManifest.copy();
						var filesSnap = files.copy();
						var runHostP2P = function()
						{
							p2pStartT = Sys.time();
							OnlineP2PTransfer.startSession(tid, true, localIps,
							function(eps)
							{
								runOnMain(function()
								{
									if (connected)
										sendJson({t: 'p2pOffer', transferId: tid, endpoints: eps});
								});
							},
							function(ok, sess)
							{
								runOnMain(function()
								{
									if (!connected || room == null)
									{
										if (isSilent) _silentHostTids.remove(tid);
										if (isGuestSeed) _guestSeedTids.remove(tid);
										OnlineP2PTransfer.cancelSession(tid);
										return;
									}
									if (!ok || sess == null)
									{
										var diag = sess != null ? sess.getDiagnosticSummary() : 'no_session';
										OnlineP2PTransfer.cancelSession(tid);
										if (isGuestSeed)
										{
											_guestSeedTids.remove(tid);
											OnlineModSync.addTransferLog('[Swarm] Guest seed P2P fallo ($tid: $diag) -> cediendo al Host');
											sendJson({t: 'modSeedFallback', transferId: tid, reason: 'seeder_p2p_fail'});
											return;
										}
										handleHostP2PFailure(tid, modF, files, streamOpt, streamExt, 'bloqueado: $diag', isSilent);
										return;
									}
									var hsMs = Math.round((Sys.time() - p2pStartT) * 1000);
									var diagOk = sess.getDiagnosticSummary();
									if (isGuestSeed)
									{
										OnlineModSync.addTransferLog('[Swarm] Guest seed P2P conectado en ${hsMs}ms ($diagOk)');
									}
									else if (!isSilent && room != null)
									{
										_p2pEverConnectedKey = room.id + '|' + modF + '|' + (room.songPath != null ? room.songPath : '');
										_p2pBlockedRetryCount = 0;
										OnlineModSync.addTransferLog('P2P UDP conectado en ${hsMs}ms ($diagOk)');
										pushLocalSystemChat('Direct link ready (${hsMs}ms) — sending files...');
									}
									var p2pTxStart = Sys.time();
									OnlineModSync.startHostUpload(tid, modF, currentManifest, files, streamOpt, function(pkt:Bytes)
									{
										return sess.sendFrame(pkt);
									}, function(doneTid:String, success:Bool)
									{
										if (success)
										{
											sys.thread.Thread.create(function()
											{
												var flushed = sess.flush(25.0);
												var wasCancelled = sess.isCancelledExplicitly() || OnlineModSync.wasExplicitlyCancelled(doneTid);
												var pktsTx = sess.packetsSent;
												var pktsRe = sess.packetsRetransmitted;
												var fDiag = sess.getDiagnosticSummary();
												OnlineP2PTransfer.cancelSession(doneTid, !(flushed && !wasCancelled));
												var txSec = Math.max(0.05, Sys.time() - p2pTxStart);
												var wireBytes:Float = OnlineModSync.takeLastUploadWireBytes(doneTid);
												var actualBytes:Float = (wireBytes > 0) ? wireBytes : upBytesEst;
												var bps = actualBytes / txSec;
												runOnMain(function()
												{
													if (wasCancelled)
													{
														if (isGuestSeed) _guestSeedTids.remove(doneTid);
														if (isSilent) _silentHostTids.remove(doneTid);
														if (!isSilentUpload && onRoomUpdated != null) onRoomUpdated();
														return;
													}
													if (flushed && connected)
													{
														if (isGuestSeed)
														{
															_guestSeedTids.remove(doneTid);
															sendJson({t: 'modComplete', transferId: doneTid});
															var secStr = Std.string(Math.round(txSec * 10) / 10);
															OnlineModSync.addTransferLog('[Swarm] Seed OK ($doneTid): ${OnlineModSync.formatBytes(actualBytes)} en ${secStr}s (${OnlineModSync.formatBytes(bps)}/s, re=${pktsRe}/$pktsTx)');
															recordNetMetric('p2p_ok', {
																role: 'seed',
																mod: modF,
																song: room != null ? room.song : '',
																mb: actualBytes / 1048576.0,
																sec: txSec,
																kbps: bps / 1024.0,
																re: '${pktsRe}/$pktsTx',
																afterCloud: _usedCloudDropThisSession
															});
															_usedCloudDropThisSession = false;
														}
														else if (isSilent)
														{
															_silentHostTids.remove(doneTid);
															_silentP2pRetryCount = 0;
															sendJson({t: 'modComplete', transferId: doneTid});
														}
														else
														{
															_p2pRetryCount = 0;
															sendJson({t: 'modComplete', transferId: doneTid});
															var secStr = Std.string(Math.round(txSec * 10) / 10);
															var sizeLabel = (streamOpt && wireBytes > 0 && upBytesEst > wireBytes * 1.03)
																? '${OnlineModSync.formatBytes(actualBytes)} (de ${OnlineModSync.formatBytes(upBytesEst)})'
																: OnlineModSync.formatBytes(actualBytes);
															var msgDone = 'Transfer complete: $sizeLabel in ${secStr}s (${OnlineModSync.formatBytes(bps)}/s)';
															OnlineModSync.addTransferLog('[Net] Envio OK: $sizeLabel en ${secStr}s (${OnlineModSync.formatBytes(bps)}/s, re=${pktsRe}/$pktsTx)');
															recordNetMetric('p2p_ok', {
																role: 'host',
																mod: modF,
																song: room != null ? room.song : '',
																mb: actualBytes / 1048576.0,
																sec: txSec,
																kbps: bps / 1024.0,
																re: '${pktsRe}/$pktsTx',
																afterCloud: _usedCloudDropThisSession
															});
															_usedCloudDropThisSession = false;
															if (!inMatch && (room == null || !room.inGame))
																pushLocalSystemChat(msgDone);
														}
													}
													else if (isGuestSeed)
													{
														_guestSeedTids.remove(doneTid);
														if (connected && !OnlineModSync.wasExplicitlyCancelled(doneTid))
														{
															OnlineModSync.addTransferLog('[Swarm] Guest seed flush timeout ($doneTid) -> cediendo al Host');
															sendJson({t: 'modSeedFallback', transferId: doneTid, reason: 'seeder_flush_timeout'});
														}
													}
													else if (connected && room != null && !OnlineModSync.wasExplicitlyCancelled(doneTid))
													{
														handleHostP2PFailure(doneTid, modF, files, streamOpt, streamExt, 'flush_timeout: $fDiag, re=$pktsRe/$pktsTx', isSilent);
													}
													else if (connected)
													{
														if (isSilent)
														{
															_silentHostTids.remove(doneTid);
															sendJson({t: 'modCancel', transferId: doneTid, reason: 'p2p_timeout'});
														}
														else
														{
															var errTxt = 'Transfer timed out (re=$pktsRe/$pktsTx)';
															OnlineModSync.addTransferLog('P2P flush timeout ($fDiag, re=$pktsRe/$pktsTx)', true);
															pushLocalSystemChat(errTxt);
															sendJson({t: 'modCancel', transferId: doneTid, reason: 'p2p_timeout'});
														}
													}
													if (!isSilentUpload && onRoomUpdated != null) onRoomUpdated();
												});
											});
										}
										else
										{
											var wasCancelled = sess.isCancelledExplicitly() || OnlineModSync.wasExplicitlyCancelled(doneTid);
											var fDiag = sess.getDiagnosticSummary();
											var pktsTx = sess.packetsSent;
											var pktsRe = sess.packetsRetransmitted;
											OnlineP2PTransfer.cancelSession(doneTid);
											runOnMain(function()
											{
												if (wasCancelled)
												{
													if (isGuestSeed) _guestSeedTids.remove(doneTid);
													if (isSilent) _silentHostTids.remove(doneTid);
													if (!isSilentUpload && onRoomUpdated != null) onRoomUpdated();
													return;
												}
												if (isGuestSeed)
												{
													_guestSeedTids.remove(doneTid);
													if (connected && !OnlineModSync.wasExplicitlyCancelled(doneTid))
													{
														OnlineModSync.addTransferLog('[Swarm] Guest seed abortado ($doneTid) -> cediendo al Host');
														sendJson({t: 'modSeedFallback', transferId: doneTid, reason: 'seeder_stalled'});
													}
													return;
												}
												if (connected && room != null && !OnlineModSync.wasExplicitlyCancelled(doneTid))
												{
													handleHostP2PFailure(doneTid, modF, files, streamOpt, streamExt, 'stalled: $fDiag, re=$pktsRe/$pktsTx', isSilent);
												}
												else if (connected)
												{
													if (isSilent)
													{
														_silentHostTids.remove(doneTid);
														sendJson({t: 'modCancel', transferId: doneTid, reason: 'p2p_stalled'});
													}
													else
													{
														var errMsg = 'Transfer interrupted — please retry.';
														OnlineModSync.addTransferLog('P2P upload abortado ($fDiag, re=$pktsRe/$pktsTx)', true);
														sendJson({t: 'modCancel', transferId: doneTid, reason: 'p2p_stalled'});
														pushLocalSystemChat(errMsg);
													}
												}
												if (!isSilentUpload && onRoomUpdated != null) onRoomUpdated();
											});
										}
									}, streamExt, false, sess.peerSupportsBundle, isSilentUpload, isGuestSeed, preferCacheSeed, sess.peerSupportsLz4);
									if (!isSilentUpload)
									{
										OnlineModSync.setTransferTransport(tid, 'P2P');
										if (onRoomUpdated != null) onRoomUpdated();
									}
								});
							},
							null,
							isSilentUpload
						);
						};
						if (!isGuestSeed && serverTransferPolicy == 'edge_only')
						{
							OnlineModSync.addTransferLog('[NetPolicy] Enrutando envio solo por edge (${OnlineCloudDrop.dynamicDropMode}) -> ${OnlineCloudDrop.dynamicRelayUrl}');
							startHostCloudDropFallback(tid, modF, manifestSnap, filesSnap, streamOpt, streamExt, isSilent, null, 0, 'server_edge', null, forceStore, dropReuse);
						}
						else if (!isGuestSeed && serverTransferPolicy == 'edge_first' && OnlineCloudDrop.dynamicRelayUrl.length > 0 && !OnlineCloudDrop.isHostCooledDown('server_edge'))
						{
							OnlineModSync.addTransferLog('[NetPolicy] Intentando edge primero (${OnlineCloudDrop.dynamicDropMode}) -> ${OnlineCloudDrop.dynamicRelayUrl} (fallback P2P)');
							startHostCloudDropFallback(tid, modF, manifestSnap, filesSnap, streamOpt, streamExt, isSilent, null, 0, 'server_edge', function()
							{
								runHostP2P();
							}, forceStore, dropReuse);
						}
						else
						{
							runHostP2P();
						}
					}
				};
				if (isGuestSeed)
				{
					var snapMan = currentManifest != null ? currentManifest.copy() : [];
					var snapFiles = files.copy();
					sys.thread.Thread.create(function()
					{
						var readyOnDisk = OnlineModSync.verifySeedFilesReady(modF, snapMan, snapFiles, preferCacheSeed, streamOpt);
						runOnMain(function()
						{
							if (!_guestSeedTids.exists(tid)) return;
							if (!readyOnDisk)
							{
								_guestSeedTids.remove(tid);
								OnlineModSync.addTransferLog('[Swarm] Pre-flight fallo ($tid) -> cediendo al Host');
								if (connected) sendJson({t: 'modSeedFallback', transferId: tid, reason: 'local_file_mismatch'});
								return;
							}
							launchUploadNow();
						});
					});
				}
				else
				{
					launchUploadNow();
				}
				#end

			case 'modTransferStarted':
				#if sys
				var tid = Std.string(msg.transferId);
				var modF = Std.string(msg.modFolder);
				var dlIsGuestSeed = (msg.isGuestSeed == true);
				_activeDownloadIsGuestSeed = dlIsGuestSeed;
				var isTemp = _lastRequestedIsTemp || (msg.isBaseSong == true);
				var streamOpt = msg.streamOptimized == true;
				var streamExt:Bool = streamOpt && ((msg.streamOptExtreme != null) ? (msg.streamOptExtreme == true) : (room != null && room.streamOptExtreme == true));
				OnlineModSync.beginGuestDownload(tid, modF, currentManifest, _lastRequestedIndices, _lastRequestedBytes, isTemp, streamOpt, streamExt);
				if (isLanMode)
				{
					OnlineModSync.setTransferTransport(tid, 'LAN');
				}
				else
				{
					_guestDeferredP2PTid = '';
					backend.DebugTrace.code('ONL:RX_START', 'tid=' + tid + ' mod=' + modF + ' files=' + _lastRequestedIndices.length + ' bytes=' + _lastRequestedBytes + ' seed=' + dlIsGuestSeed);
					if (!dlIsGuestSeed && serverTransferPolicy == 'edge_only')
					{
						_cloudDropWatchdogGraceUntil = (localMonotonicMs() / 1000.0) + 120.0;
						OnlineModSync.addTransferLog('[NetPolicy] Esperando relay edge del servidor ($tid)...');
						OnlineModSync.setTransferTransport(tid, 'DROP');
						if (onRoomUpdated != null) onRoomUpdated();
						return;
					}
					if (!dlIsGuestSeed && serverTransferPolicy == 'edge_first' && OnlineCloudDrop.dynamicRelayUrl.length > 0)
					{
						_guestDeferredP2PTid = tid;
						_cloudDropWatchdogGraceUntil = (localMonotonicMs() / 1000.0) + 120.0;
						OnlineModSync.addTransferLog('[NetPolicy] Esperando edge primero ($tid; P2P listo si falla)...');
						OnlineModSync.setTransferTransport(tid, 'DROP');
						if (onRoomUpdated != null) onRoomUpdated();
						return;
					}
					startGuestP2PSession(tid, dlIsGuestSeed);
				}
				if (onRoomUpdated != null) onRoomUpdated();
				#end

			case 'p2pPeer':
				#if sys
				var tid:String = msg.transferId != null ? Std.string(msg.transferId) : '';
				var eps:Array<OnlineP2PTransfer.P2PEndpoint> = [];
				if (Std.isOfType(msg.endpoints, Array))
				{
					for (rawEp in (cast msg.endpoints : Array<Dynamic>))
					{
						if (rawEp == null || rawEp.ip == null || rawEp.port == null) continue;
						eps.push({
							ip: Std.string(rawEp.ip),
							port: Std.int(rawEp.port),
							kind: rawEp.kind != null ? Std.string(rawEp.kind) : 'stun'
						});
					}
				}
				if (tid.length > 0 && eps.length > 0)
				{
					if (_deferredPeerSkinP2PTids.exists(tid))
					{
						_deferredPeerSkinP2PTids.remove(tid);
						OnlineModSync.addTransferLog('[NetPolicy] Skin host paso a P2P directo ($tid) -> abriendo sesion recv');
						startPeerSkinP2PRecv(tid, eps);
					}
					else if (_guestDeferredP2PTid == tid)
					{
						_guestDeferredP2PTid = '';
						OnlineModSync.addTransferLog('[NetPolicy] Host paso a P2P directo ($tid) -> abriendo sesion guest');
						startGuestP2PSession(tid, false, eps);
					}
					else
						OnlineP2PTransfer.onPeerEndpoints(tid, eps);
				}
				#end

			case 'voicePeer':
				#if sys
				var fromId:String = msg.from != null ? Std.string(msg.from) : '';
				var vEps:Array<OnlineP2PTransfer.P2PEndpoint> = [];
				if (Std.isOfType(msg.endpoints, Array))
				{
					for (rawEp in (cast msg.endpoints : Array<Dynamic>))
					{
						if (rawEp == null || rawEp.ip == null || rawEp.port == null) continue;
						var vp = Std.int(rawEp.port);
						if (vp > 0 && vp <= 65535)
						{
							vEps.push({
								ip: Std.string(rawEp.ip),
								port: vp,
								kind: rawEp.kind != null ? Std.string(rawEp.kind) : 'stun'
							});
						}
					}
				}
				if (fromId.length > 0 && vEps.length > 0)
					OnlineP2PVoice.onPeerOffer(fromId, vEps);
				#end

			case 'p2pFallback':
				#if sys
				var tid:String = msg.transferId != null ? Std.string(msg.transferId) : '';
				if (tid.length > 0)
				{
					var skinFb = _skinFallbackToP2P.get(tid);
					if (skinFb != null)
					{
						_skinFallbackToP2P.remove(tid);
						skinFb.fn();
					}
					else
					{
						OnlineP2PTransfer.onPeerFallback(tid);
					}
				}
				#end

			case 'voiceSpeak':
				var vsFrom:String = msg.from != null ? Std.string(msg.from).trim() : '';
				var vsLvl:Float = msg.level != null ? Std.parseFloat(Std.string(msg.level)) : 0.0;
				if (vsFrom.length > 0 && !Math.isNaN(vsLvl))
					OnlineVoiceChat.setRemoteVisualSpeakingLevel(vsFrom, vsLvl);

			case 'peerSkinAvailable':
				#if sys
				handlePeerSkinAvailable(msg);
				#end

			case 'peerSkinSend':
				#if sys
				handlePeerSkinSend(msg);
				#end

			case 'peerSkinRecv':
				#if sys
				handlePeerSkinRecv(msg);
				#end

			case 'p2pDropUrl':
				#if sys
				var tid:String = msg.transferId != null ? Std.string(msg.transferId) : '';
				var dropUrl:String = msg.url != null ? Std.string(msg.url).trim() : '';
				var pIdx:Int = msg.partIdx != null ? Std.int(msg.partIdx) : 0;
				var totParts:Int = msg.totalParts != null ? Std.int(msg.totalParts) : 0;
				var isLiveStream:Bool = (msg.stream == true);
				if (tid.length > 0 && _activePeerSkinRecvs.exists(tid))
				{
					_deferredPeerSkinP2PTids.remove(tid);
					if (OnlineCloudDrop.isAllowedDropUrl(dropUrl))
					{
						OnlineP2PTransfer.cancelSession(tid);
						downloadPeerSkinDropUrl(tid, dropUrl);
					}
				}
				else if (tid.length > 0 && OnlineCloudDrop.isAllowedDropUrl(dropUrl))
				{
					var srcTid:String = msg.srcTid != null ? Std.string(msg.srcTid).trim() : '';
					if (srcTid.length > 0)
					{
						_dropUsedSrcTid.set(tid, true);
						OnlineModSync.setAcceptedDownloadSrcTid(tid, srcTid);
					}
					if (_guestDeferredP2PTid == tid) _guestDeferredP2PTid = '';
					_cloudDropWatchdogGraceUntil = (localMonotonicMs() / 1000.0) + Math.max(60.0, OnlineCloudDrop.dynamicTimeoutSec);
					OnlineP2PTransfer.cancelSession(tid);
					OnlineModSync.setTransferTransport(tid, isLiveStream ? 'LIVE' : 'DROP');
					if (onRoomUpdated != null) onRoomUpdated();
					enqueueCloudDropDownload(tid, dropUrl, pIdx, totParts, isLiveStream);
				}
				else if (tid.length > 0 && dropUrl.length > 0)
				{
					OnlineModSync.addTransferLog('Cloud Drop URL bloqueada/invalida: $dropUrl', true);
				}
				#end

			case 'modAck':
				#if sys
				OnlineModSync.onHostAck(Std.string(msg.transferId), Std.int(msg.seq));
				#end

			case 'modHostProgress':
				#if sys
				var hpTid:String = msg.transferId != null ? Std.string(msg.transferId) : '';
				var hpPct:Int = msg.percent != null ? Std.int(msg.percent) : 0;
				var hpBps:Float = msg.bps != null ? Std.parseFloat(Std.string(msg.bps)) : 0.0;
				if (Math.isNaN(hpBps) || !Math.isFinite(hpBps) || hpBps < 0) hpBps = 0.0;
				var hpDone:Int = msg.doneBytes != null ? Std.int(msg.doneBytes) : 0;
				var hpTot:Int = msg.totalBytes != null ? Std.int(msg.totalBytes) : 0;
				var hpLbl:String = msg.label != null ? Std.string(msg.label) : '';
				OnlineModSync.setExternalHostUploadProgress(hpTid, hpDone, hpTot, hpBps, hpLbl, hpPct);
				#end
				if (onRoomUpdated != null) onRoomUpdated();

			case 'modProgress':
				if (room != null && room.members != null)
				{
					var cid = Std.string(msg.id);
					for (m in room.members)
					{
						if (m.id == cid)
						{
							m.modPercent = Std.int(msg.percent);
							break;
						}
					}
					if (onRoomUpdated != null) onRoomUpdated();
				}

			case 'modUploadDone':
				#if sys
				var doneTidNotice = Std.string(msg.transferId);
				if (_guestDeferredP2PTid == doneTidNotice) _guestDeferredP2PTid = '';
				OnlineP2PTransfer.cancelSession(doneTidNotice);
				if (isCloudDropTransferInFlight(doneTidNotice))
				{
					// host finished uploading.upak parts to cloud drop, while guest is still downloading them over HTTPS
					// defer onGuestUploadDoneNotice until enqueueCloudDropDownload finishes feeding all parts
					markCloudDropUploadDoneNotice(doneTidNotice);
				}
				else
				{
					completeGuestUploadNoticeNow(doneTidNotice);
				}
				#end

			case 'modTransferUnavailable':
				var unavailReason:String = msg.reason != null ? Std.string(msg.reason) : '';
				if (isPassiveSpectator())
				{
					_passiveSyncUnavailable = true;
					pendingModPrompt = null;
					_pendingPassiveMatchData = null;
					pushLocalSystemChat('Observer mode: local mod files unavailable — live chat and scores remain active.');
				}
				else
				{
					_syncFailureNotice = (unavailReason == 'no_provider')
						? backend.Language.getPhrase('online_sync_no_provider', 'Song host unavailable - tap Retry.')
						: backend.Language.getPhrase('online_sync_failed_short', 'Sync failed - tap Retry.');
					if (onSyncNotice != null) onSyncNotice(_syncFailureNotice);
				}
				if (onModPromptChanged != null) onModPromptChanged();
				if (onRoomUpdated != null) onRoomUpdated();

			case 'modSyncRetry':
				#if sys
				if (connected && room != null && !inMatch && !isSongProvider() && !isPassiveSpectator())
				{
					var delayMs:Int = msg.delayMs != null ? Std.int(msg.delayMs) : 2500;
					var delaySec = Math.max(1.5, Math.min(6.0, delayMs / 1000.0));
					var myEpoch = _manifestEpoch;
					sys.thread.Thread.create(function()
					{
						Sys.sleep(delaySec);
						runOnMain(function()
						{
							if (myEpoch == _manifestEpoch && connected && room != null && !inMatch && !isSongProvider())
								requestSongResync(true);
						});
					});
				}
				#end

			case 'modCancel':
				#if sys
				var tid = msg.transferId != null ? Std.string(msg.transferId) : '';
				var cancelReason = msg.reason != null ? Std.string(msg.reason) : '';
				if (tid.length > 0) _skinFallbackToP2P.remove(tid);
				if (tid.length > 0 && _activePeerSkinRecvs.exists(tid))
				{
					var skinRec = _activePeerSkinRecvs.get(tid);
					_activePeerSkinRecvs.remove(tid);
					_deferredPeerSkinP2PTids.remove(tid);
					OnlineP2PTransfer.cancelSession(tid);
					if (skinRec != null && skinRec.ownerId != null && skinRec.ownerId.length > 0 && skinRec.skinKey != null && skinRec.skinKey.length > 0)
					{
						_requestedPeerSkinKeys.remove(skinRec.ownerId + ':' + skinRec.skinKey);
						_requestedSkinKeyInFlight.remove(skinRec.skinKey.toLowerCase());
						if (cancelReason == 'song_changed' && connected && room != null && room.allowSkins && !inMatch)
						{
							var retryOwner = skinRec.ownerId;
							var retryKey = skinRec.skinKey;
							var retryRoomId = room.id;
							sys.thread.Thread.create(function()
							{
								Sys.sleep(1.2);
								runOnMain(function()
								{
									if (!connected || room == null || room.id != retryRoomId || !room.allowSkins || inMatch) return;
									if (!shouldDisplayPlayerSkin(retryOwner)) return;
									var stillHas = false;
									if (room.members != null)
									{
										for (rm in room.members)
										{
											if (rm != null && rm.id == retryOwner && rm.skin != null && OnlineCharPreviewUtil.sanitizeSkinKey(rm.skin) == retryKey)
											{
												stillHas = true;
												break;
											}
										}
									}
									if (stillHas)
									{
										backend.DebugTrace.code('ONL:SKIN_RETRY', 'owner=' + retryOwner + ' key=' + retryKey + ' reason=song_changed');
										sendJson({t: 'requestPeerSkin', ownerId: retryOwner, skinKey: retryKey});
									}
								});
							});
						}
					}
					sendClientPresenceFlags(true);
					return;
				}
				var isSeedFb = (msg.seedFallback == true);
				var isSilentHostCancel = (tid.length > 0 && _silentHostTids.exists(tid));
				var isGuestSeedCancel = (tid.length > 0 && _guestSeedTids.exists(tid));
				if (isSilentHostCancel || isGuestSeedCancel)
				{
					if (isSilentHostCancel) _silentHostTids.remove(tid);
					if (isGuestSeedCancel) _guestSeedTids.remove(tid);
					OnlineModSync.cancelTransfer(tid);
					OnlineP2PTransfer.cancelSession(tid);
					if (isSilentHostCancel) clearCloudDropQueue(tid);
					return;
				}
				_activeDownloadIsGuestSeed = false;
				if (tid.length > 0)
				{
					OnlineModSync.cancelTransfer(tid);
					OnlineP2PTransfer.cancelSession(tid);
					clearCloudDropQueue(tid);
				}
				else
				{
					OnlineModSync.cancelAll();
					OnlineP2PTransfer.cancelAll();
					clearCloudDropQueue();
				}
				if (cancelReason.startsWith('drop_failed') && isSongProvider() && connected && room != null && _hostDropMeta.exists(tid))
				{
					var dMeta = _hostDropMeta.get(tid);
					var wasCachedRef = _hostDropCachedKeyByTid.exists(tid) ? _hostDropCachedKeyByTid.get(tid) : null;
					if (wasCachedRef != null && wasCachedRef.bucket.length > 0)
					{
						_hostDropCachedKeyByTid.remove(tid);
						removeHostDropUrlCacheEntry(wasCachedRef.bucket, wasCachedRef.srcTid);
						OnlineModSync.addTransferLog('[Net] Cloud Drop cache expirado — re-subiendo paquete ($tid)...');
						startHostCloudDropFallback(tid, dMeta.modF, dMeta.manifest, dMeta.files, dMeta.streamOpt, dMeta.streamExt, dMeta.silent, dMeta.excluded, dMeta.retries, 'server_edge', null, false, false);
						if (onRoomUpdated != null) onRoomUpdated();
						return;
					}
					var parts = cancelReason.split(':');
					var failedHost = (parts.length > 1) ? parts[1].trim() : '';
					if (failedHost.length > 0)
					{
						OnlineCloudDrop.markProviderBlocked(failedHost);
						if (!dMeta.excluded.contains(failedHost)) dMeta.excluded.push(failedHost);
					}
					if (dMeta.retries < 2 && dMeta.excluded.length < 4)
					{
						dMeta.retries++;
						OnlineModSync.addTransferLog('[Net] Guest bloqueo host Cloud Drop (${failedHost.length > 0 ? failedHost : "actual"}) — reintentando con otro proveedor (${dMeta.retries}/2)...');
						pushLocalSystemChat('[Net] Switching backup download provider (${dMeta.retries}/2)...');
						startHostCloudDropFallback(tid, dMeta.modF, dMeta.manifest, dMeta.files, dMeta.streamOpt, dMeta.streamExt, dMeta.silent, dMeta.excluded, dMeta.retries);
						if (onRoomUpdated != null) onRoomUpdated();
						return;
					}
				}
				if (tid.length > 0) { _hostDropMeta.remove(tid); _hostDropCachedKeyByTid.remove(tid); _dropUsedSrcTid.remove(tid); if (_guestDeferredP2PTid == tid) _guestDeferredP2PTid = ''; } else { _hostDropMeta.clear(); _hostDropCachedKeyByTid.clear(); _guestDeferredP2PTid = ''; }
				if (cancelReason == 'p2p_link_fallback' && connected && room != null && !isSongProvider() && _lastCancelledPrompt != null && !inMatch)
				{
					var fbPrompt = _lastCancelledPrompt;
					var fbPct:Int = (_lastRequestedBytes > 0 && currentManifest != null) ? 0 : 0;
					OnlineModSync.addTransferLog('[Net] P2P agoto 6/6 — intentando descarga por link (${fbPrompt.modTitle})...');
					startAutoMirrorThenP2P(fbPrompt, fbPct);
					if (onRoomUpdated != null) onRoomUpdated();
					return;
				}
				if (cancelReason == 'p2p_retry' && connected && room != null && !isSongProvider() && _lastGuestDiffMeta != null && currentManifest != null && currentManifest.length > 0)
				{
					if (!isSeedFb) _guestRetryAttempts++;
					var rEpoch = _guestRetryEpoch;
					var meta = _lastGuestDiffMeta;
					var snapManifest = currentManifest.copy();
					var delaySec:Float = isSeedFb ? 0.15 : ((_guestRetryAttempts <= 3) ? 0.35 : 2.60);
					OnlineModSync.addTransferLog(isSeedFb
						? '[Swarm] Fallback a Host directo ($tid) — retomando faltantes en ${delaySec}s...'
						: 'Guest P2P retry #$_guestRetryAttempts ($tid) — retomando faltantes en ${delaySec}s...');
					sys.thread.Thread.create(function()
					{
						Sys.sleep(delaySec);
						runOnMain(function()
						{
							if (rEpoch != _guestRetryEpoch || !connected || room == null || isSongProvider()) return;
							OnlineModSync.diffManifestAsync(meta.modFolder, meta.songPath, snapManifest, meta.isTemp, meta.streamOpt, function(diffRes)
							{
								if (rEpoch != _guestRetryEpoch || !connected || room == null || isSongProvider()) return;
								if (diffRes.missing.length == 0)
								{
									_guestRetryAttempts = 0;
									if (!meta.isTemp) OnlineModSync.ensureModRegisteredAndEnabled(meta.modFolder);
									if (!isPassiveSpectator())
										sendJson({t: 'modStatus', state: 'ready', percent: 100, missingFiles: 0, missingBytes: 0});
									if (onSongPreviewReady != null) onSongPreviewReady();
									if (onRoomUpdated != null) onRoomUpdated();
									tryLaunchPendingPassiveMatch();
									return;
								}
								var totalManB = 0.0;
								for (me in snapManifest) if (me != null && me.s > 0) totalManB += me.s;
								var resumePct:Int = (totalManB > 0) ? Std.int(Math.min(99, Math.round(((totalManB - diffRes.missingBytes) / totalManB) * 100))) : 0;
								_lastRequestedIndices = diffRes.missing.copy();
								_lastRequestedBytes = diffRes.missingBytes;
								_lastRequestedIsTemp = meta.isTemp;
								_lastRequestedIsOpt = meta.streamOpt;
								if (!isPassiveSpectator())
								{
									sendJson({
										t: 'modStatus',
										state: 'downloading',
										percent: resumePct,
										missingFiles: diffRes.missing.length,
										missingBytes: diffRes.missingBytes
									});
								}
								sendJson({t: 'modRequest', files: diffRes.missing, dropReuse: true});
								if (onRoomUpdated != null) onRoomUpdated();
							}, meta.streamExt, currentMatchMirrorUrl);
						});
					});
					if (onRoomUpdated != null) onRoomUpdated();
					return;
				}
				if (isPassiveSpectator() && _pendingPassiveMatchData != null)
				{
					_pendingPassiveMatchData = null;
					pushLocalSystemChat('Observer mode: local mod files unavailable — live chat and scores remain active.');
				}
				if (cancelReason.length > 0 && cancelReason != 'cancelled_by_user' && cancelReason != 'silent_stop')
					OnlineModSync.addTransferLog('Transferencia cancelada ($tid): $cancelReason', cancelReason != 'song_changed');
				if (cancelReason == 'p2p_blocked')
					pushLocalSystemChat('Direct transfer blocked by network/firewall. Try Wi-Fi or install the mod manually.');
				else if (cancelReason == 'p2p_timeout' || cancelReason == 'drop_upload_failed' || cancelReason.startsWith('drop_failed'))
					pushLocalSystemChat('[Net] Transferencia cancelada: $cancelReason (ver logs/uli_online_tech.log)');
				#end
				if (onRoomUpdated != null) onRoomUpdated();

			case 'enterPlayState':
				if (onEnterPlayState != null) onEnterPlayState(msg);
				else launchPlayStateFromMatch(msg);

			case 'readyProgress':
				var rc:Int = msg.readyCount != null ? Std.int(msg.readyCount) : 0;
				var tc:Int = msg.totalCount != null ? Std.int(msg.totalCount) : 0;
				if (onReadyProgress != null) onReadyProgress(rc, tc);

			case 'startSong':
				if (onStartSong != null) onStartSong(msg);
				else _bufferedStartSong = msg;

			case 'clockSync':
				if (onClockSync != null) onClockSync(msg);

			case 'mechKey':
				if (onRemoteMechKey != null) onRemoteMechKey(msg);

			case 'fpsUpdate':
				var fFrom:String = msg.from != null ? Std.string(msg.from) : '';
				var fVal = Std.int(Math.max(0, Math.min(9999, Math.round(parseFloatField(msg.fps, 0)))));
				var fRow = liveScores.get(fFrom);
				if (fRow != null && fVal > 0) fRow.fps = fVal;
				if (onRemoteFpsUpdate != null) onRemoteFpsUpdate();

			case 'noteHit':
				if (isDuplicateGameplayEvent(msg)) return;
				updateRemoteLiveScore(msg);
				if (onRemoteNoteHit != null) onRemoteNoteHit(msg);

			case 'noteMiss':
				if (isDuplicateGameplayEvent(msg)) return;
				updateRemoteLiveScore(msg);
				if (onRemoteNoteMiss != null) onRemoteNoteMiss(msg);

			case 'strumPlay':
				if (onRemoteStrumPlay != null) onRemoteStrumPlay(msg);

			case 'charPlay':
				var cpAnim:String = (msg != null && msg.anim != null) ? Std.string(msg.anim) : '';
				if (cpAnim.startsWith('__mech_'))
				{
					if (onRemoteMechAction != null) onRemoteMechAction(msg);
				}
				else if (onRemoteCharPlay != null)
				{
					onRemoteCharPlay(msg);
				}

			case 'lobbyPose':
				var poseFrom:String = msg.from != null ? Std.string(msg.from) : '';
				var poseDir:Int = msg.dir != null ? Std.int(msg.dir) : 0;
				var poseHold = (msg.hold == true);
				var poseMiss = (msg.miss == true);
				if (onLobbyPose != null && poseFrom.length > 0)
					onLobbyPose(poseFrom, poseDir, poseHold, poseMiss);

			case 'lobbyEmote':
				var emFrom:String = msg.from != null ? Std.string(msg.from) : '';
				var emAnim:String = msg.anim != null ? Std.string(msg.anim).trim().substr(0, 48) : '';
				if (emFrom.length > 0 && emAnim.length > 0)
				{
					if (inMatch && onMatchEmote != null)
						onMatchEmote(emFrom, emAnim);
					else if (onLobbyEmote != null)
						onLobbyEmote(emFrom, emAnim);
				}

			case 'lobbyMove':
				var moveFrom:String = msg.from != null ? Std.string(msg.from) : '';
				var moveOx:Float = msg.ox != null ? Std.parseFloat(Std.string(msg.ox)) : 0.0;
				var moveOy:Float = msg.oy != null ? Std.parseFloat(Std.string(msg.oy)) : 0.0;
				if (moveFrom.length > 0 && !Math.isNaN(moveOx) && !Math.isNaN(moveOy))
				{
					var clampedX = Math.max(-420, Math.min(420, moveOx));
					var clampedY = Math.max(-240, Math.min(240, moveOy));
					lobbyCharOffsets.set(moveFrom, {ox: clampedX, oy: clampedY});
					if (onLobbyMove != null)
						onLobbyMove(moveFrom, clampedX, clampedY);
				}

			case 'matchResults':
				var hadLocalCoop:Bool = LocalCoopManager.isActiveInMatch();
				var localWasBf:Bool = playsAsBF();
				#if sys
				if (inMatch) OnlineModSync.addTechLog('NET', 'Match reset: matchResults');
				#end
				inMatch = false;
				_pendingPassiveMatchData = null;
				backend.Mods.onlineModCacheRoot = '';
				backend.Mods.onlineStrictCacheOnly = false; backend.Mods.onlineManifestAllowed = null;
				backend.VSliceModCompat.onlineForceActive = false; backend.CNECompact.onlineForceActive = false;
				restoreMatchShadersOverride();
				var rows:Array<OnlineResultRow> = [];
				var hasLocalP2Row:Bool = false;
				if (Std.isOfType(msg.results, Array))
				{
					for (r in (cast msg.results : Array<Dynamic>))
					{
						var rr:OnlineResultRow = cast r;
						if (rr != null && (rr.displayName == null || rr.displayName.trim().length == 0))
							rr.displayName = resolveDisplayName(rr.id, rr.name, rr.isAccount);
						if (rr != null && rr.id == LocalCoopManager.LOCAL_P2_ID)
							hasLocalP2Row = true;
						rows.push(rr);
					}
				}
				var resWinCond:String = msg.winCondition != null ? Std.string(msg.winCondition) : matchWinCondition;
				var resWinnerId:String = msg.winnerId != null ? Std.string(msg.winnerId) : '';
				var resBfScore:Int = msg.bfTeamScore != null ? Std.int(msg.bfTeamScore) : 0;
				var resDadScore:Int = msg.dadTeamScore != null ? Std.int(msg.dadTeamScore) : 0;
				if (hadLocalCoop && !hasLocalP2Row)
				{
					var esLang:Bool = (backend.ClientPrefs.data != null && backend.ClientPrefs.data.language != null
						&& backend.ClientPrefs.data.language.toLowerCase().startsWith('es'));
					var p2Name:String = LocalCoopManager.getP2DisplayName(esLang);
					var p2Bf:Bool = LocalCoopManager.getP2BfSide(localWasBf);
					var p2Acc:Float = LocalCoopManager.getP2Accuracy();
					rows.push({
						id: LocalCoopManager.LOCAL_P2_ID,
						name: p2Name,
						displayName: p2Name,
						isAccount: false,
						bfSide: p2Bf,
						slotIndex: 0,
						skin: LocalCoopManager.p2Skin,
						score: LocalCoopManager.p2Score,
						misses: LocalCoopManager.p2Misses,
						accuracy: p2Acc,
						sicks: LocalCoopManager.p2Hits,
						goods: 0,
						bads: 0,
						shits: 0,
						maxCombo: LocalCoopManager.p2Combo,
						ratingFC: (LocalCoopManager.p2Misses == 0 && LocalCoopManager.p2Hits > 0) ? 'FC' : ''
					});
					if (p2Bf) resBfScore += LocalCoopManager.p2Score;
					else resDadScore += LocalCoopManager.p2Score;
					var lowCond = (resWinCond != null) ? resWinCond.toLowerCase() : 'score';
					rows.sort(function(a:OnlineResultRow, b:OnlineResultRow):Int {
						if (lowCond == 'accuracy' || lowCond == 'acc')
						{
							if (b.accuracy != a.accuracy) return b.accuracy > a.accuracy ? 1 : -1;
							return b.score - a.score;
						}
						if (lowCond == 'misses' || lowCond == 'miss')
						{
							if (a.misses != b.misses) return a.misses - b.misses;
							return b.score - a.score;
						}
						if (b.score != a.score) return b.score - a.score;
						return b.accuracy > a.accuracy ? 1 : (b.accuracy < a.accuracy ? -1 : 0);
					});
					if (rows.length >= 2)
					{
						var r0 = rows[0];
						var r1 = rows[1];
						var tied = (lowCond == 'accuracy' || lowCond == 'acc')
							? (Math.abs(r0.accuracy - r1.accuracy) < 0.01 && r0.score == r1.score)
							: ((lowCond == 'misses' || lowCond == 'miss') ? (r0.misses == r1.misses && r0.score == r1.score) : (r0.score == r1.score));
						resWinnerId = tied ? 'TIE' : r0.id;
					}
				}
				lastResults = {
					song: msg.song != null ? Std.string(msg.song) : '',
					diff: msg.diff != null ? Std.string(msg.diff) : '',
					modFolder: msg.modFolder != null ? Std.string(msg.modFolder) : '',
					winCondition: resWinCond,
					winnerId: resWinnerId,
					bfTeamScore: resBfScore,
					dadTeamScore: resDadScore,
					results: rows
				};
				if (onMatchResults != null) onMatchResults(lastResults);

			case 'returnLobby':
				var reason = msg.reason != null ? Std.string(msg.reason) : 'Returned to lobby.';
				#if sys
				if (inMatch) OnlineModSync.addTechLog('NET', 'Match reset: returnLobby ($reason)');
				#end
				inMatch = false;
				_pendingPassiveMatchData = null;
				backend.Mods.onlineModCacheRoot = '';
				backend.Mods.onlineStrictCacheOnly = false; backend.Mods.onlineManifestAllowed = null;
				backend.VSliceModCompat.onlineForceActive = false; backend.CNECompact.onlineForceActive = false;
				restoreMatchShadersOverride();
				if (onReturnLobby != null) onReturnLobby(reason);

			case 'error':
				var errMsg = msg.message != null ? Std.string(msg.message) : 'Server error';
				var errCode = msg.code != null ? Std.string(msg.code) : '';
				lastError = errMsg;
				if (errCode == 'ACCOUNT_BANNED')
				{
					lastBanNotice = errMsg;
					account = null;
					OnlineServerExt.resetSession(false);
					_autoBlocked = true;
					clearSavedAuth();
					backend.ClientPrefs.saveSettings();
					if (onAccountUpdated != null) onAccountUpdated();
					OnlineServerExt.resetSession(true);
					if (onErrorMessage != null) onErrorMessage(errMsg);
				}
				else if (errCode == 'VERSION_MISMATCH')
				{
					if (!quietMode)
					{
						var lang:String = (backend.ClientPrefs.data != null && backend.ClientPrefs.data.language != null) ? backend.ClientPrefs.data.language.toLowerCase() : '';
						var title = StringTools.startsWith(lang, 'es') ? 'Version Incompatible' : 'Version Mismatch';
						reportDetailedError(title, errMsg);
					}
					if (!quietMode && onErrorMessage != null) onErrorMessage(errMsg);
				}
				else if (errCode == 'OUTDATED_VERSION' || errCode == 'INTEGRITY_FAILED' || errCode == 'PROTOCOL_MISMATCH')
				{
					_autoBlocked = true;
					if (!quietMode && (!isLanMode || errCode == 'PROTOCOL_MISMATCH'))
					{
						var title = errCode == 'INTEGRITY_FAILED' ? 'Build Integrity Verification Failed' : 'Update Required for Uli Online';
						reportDetailedError(title, errMsg);
					}
				}
				else if (errCode == 'WRONG_PASSWORD' && !quietMode && onRoomPasswordRequired != null)
				{
					onRoomPasswordRequired(errMsg);
				}
				else if (!quietMode && onErrorMessage != null)
				{
					onErrorMessage(errMsg);
				}

			default:
				OnlineServerExt.handleServerMessage(t, msg);
		}
	}

	static function updateRemoteLiveScore(msg:Dynamic)
	{
		if (msg == null) return;
		var fromId:String = msg.from != null ? Std.string(msg.from) : '';
		var sc:Int = msg.score != null ? Std.int(msg.score) : 0;
		var ms:Int = msg.misses != null ? Std.int(msg.misses) : 0;
		var ac:Float = msg.acc != null ? Std.parseFloat(Std.string(msg.acc)) : 100.0;

		var row = liveScores.get(fromId);
		if (row != null)
		{
			row.score = sc;
			row.misses = ms;
			row.accuracy = ac;
			if (msg.fps != null)
			{
				var fv = Std.int(Math.max(0, Math.min(9999, Math.round(parseFloatField(msg.fps, 0)))));
				if (fv > 0) row.fps = fv;
			}
		}
		var opp = getRemotePlayer();
		if (opp == null || opp.id == fromId)
		{
			remoteScore = sc;
			remoteMisses = ms;
			remoteAccuracy = ac;
		}
	}

	static function handleIncomingManifest(msg:Dynamic)
	{
		var myEpoch:Int = ++_manifestEpoch;
		_diffInFlight = false;
		_syncStuckSince = 0.0;
		_syncRetryUiNotified = false;
		_syncFailureNotice = '';
		pendingModPrompt = null;
		_lastCancelledPrompt = null;
		_passiveSyncUnavailable = false;
		if (room == null || !room.inGame) _pendingPassiveMatchData = null;
		#if sys
		_p2pRetryCount = 0;
		_guestRetryAttempts = 0;
		_p2pRetryEpoch++;
		_guestRetryEpoch++;
		_lastGuestDiffMeta = null;
		OnlineModSync.cancelAll();
		OnlineP2PTransfer.cancelAll();
		clearCloudDropQueue();
		#end

		var isBase = msg.isBaseSong == true;
		var syncMode:String = msg.syncMode != null ? Std.string(msg.syncMode) : 'song';
		var streamOpt = (!isBase) && (msg.streamOptimized == true);
		var streamExt:Bool = streamOpt && ((msg.streamOptExtreme != null) ? (msg.streamOptExtreme == true) : (room != null && room.streamOptExtreme == true));
		var isTempCache = (!isBase) && OnlineCloudDrop.dynamicPreferTempCache;
		var modFolder:String = msg.modFolder != null ? Std.string(msg.modFolder) : '';
		var modTitle:String = msg.modTitle != null ? Std.string(msg.modTitle) : modFolder;
		var mirrorUrl:String = msg.mirrorUrl != null ? online.mods.GameBananaClient.sanitizeExternalMirrorUrl(Std.string(msg.mirrorUrl)) : '';
		var mirrorDlUrl:String = msg.mirrorDlUrl != null ? online.mods.GameBananaClient.sanitizeDlUrl(Std.string(msg.mirrorDlUrl)) : '';
		currentMatchMirrorUrl = mirrorUrl;
		clearFullModPrompt();
		var incomingChartHash:String = msg.chartHash != null ? Std.string(msg.chartHash).trim().toLowerCase() : '';
		if (!~/^[a-f0-9]{64}$/.match(incomingChartHash)) incomingChartHash = '';
		var song:String = msg.song != null ? Std.string(msg.song) : '';
		var songPath:String = msg.songPath != null ? Std.string(msg.songPath) : song;
		var diff:String = msg.diff != null ? Std.string(msg.diff) : 'Hard';

		var roomVtMsg:String = resolveRoomVoiceTrack(room, msg);
		var hasLocalBaseVanilla = isBase && checkLocalBaseSongExists(songPath, diff);
		var hasLocalBase = isBase && checkLocalBaseSongExists(songPath, diff, roomVtMsg, song);
		if (isBase && modFolder.length == 0)
			modFolder = OnlineModSync.BASE_ONLINE_MOD_FOLDER;

		var manifest:Array<ModManifestEntry> = [];
		var manifestSumBytes:Float = 0;
		var hasSkinEntries = false;
		var realManifestCount = 0;
		if (Std.isOfType(msg.files, Array))
		{
			for (f in (cast msg.files : Array<Dynamic>))
			{
				if (manifest.length >= OnlineModSync.MAX_MANIFEST_FILES) break;
				if (f == null || f.p == null)
				{
					// keep 1:1 manifest indices with Host/Server; never shift subsequent indices
					manifest.push({p: '', s: 0, c: ''});
					continue;
				}
				var pStr = Std.string(f.p);
				var fSz = Std.int(f.s);
				if (!OnlineModSync.isSafeRelativePath(pStr) || fSz < 0 || fSz > OnlineModSync.MAX_SINGLE_FILE_BYTES
					|| (manifestSumBytes + fSz > OnlineModSync.MAX_MANIFEST_TOTAL_BYTES))
				{
					manifest.push({p: '', s: 0, c: ''});
					continue;
				}
				manifestSumBytes += fSz;
				var pLow = pStr.toLowerCase();
				if (pLow.startsWith('_online_skins/'))
				{
					var skinRel = pLow.substr('_online_skins/'.length);
					var slashIdx:Int = skinRel.indexOf('/');
					var manSkinKey:String = (slashIdx > 0) ? skinRel.substr(0, slashIdx) : skinRel;
					if (manSkinKey.length > 0 && !isSkinKeyUsedByVisiblePlayer(manSkinKey))
					{
						// hidden-user skin: keep manifest index 1:1 with Host/Server, skip downloading into modsCache/
						manifest.push({p: '', s: 0, c: ''});
						continue;
					}
					hasSkinEntries = true;
				}
				manifest.push({
					p: pStr,
					s: fSz,
					c: f.c != null ? Std.string(f.c) : ''
				});
				realManifestCount++;
			}
		}

		if (hasLocalBase && (!hasSkinEntries || isPassiveSpectator()))
		{
			currentManifest = [];
			matchStrictCache = false;
			if (!isPassiveSpectator())
				sendJson({t: 'modStatus', state: 'ready', percent: 100, missingFiles: 0, missingBytes: 0});
			if (onModPromptChanged != null) onModPromptChanged();
			if (onSongPreviewReady != null) onSongPreviewReady();
			tryLaunchPendingPassiveMatch();
			return;
		}
		if (hasLocalBaseVanilla && (!hasLocalBase || hasSkinEntries))
		{
			// guest already has the vanilla base song locally
			// (e.g. V-Slice sky mix files from host) while preserving 1:1 manifest indices with Host/Server
			var keepCount = 0;
			var wantOverlayFiles = !hasLocalBase && !isPassiveSpectator();
			for (i in 0...manifest.length)
			{
				var e = manifest[i];
				if (e == null || e.p == null || e.p.length == 0)
				{
					manifest[i] = {p: '', s: 0, c: ''};
					continue;
				}
				var pLow = e.p.toLowerCase();
				var isSkin:Bool = pLow.startsWith('_online_skins/');
				var isMissingOverlay = wantOverlayFiles && !isSkin
					&& !backend.Paths.anyExists('assets/shared/' + e.p)
					&& !backend.Paths.anyExists('assets/' + e.p);
				if (isSkin || isMissingOverlay)
					keepCount++;
				else
					manifest[i] = {p: '', s: 0, c: ''};
			}
			realManifestCount = keepCount;
			isTempCache = true;
			if (realManifestCount == 0)
			{
				currentManifest = [];
				matchStrictCache = false;
				if (!isPassiveSpectator())
					sendJson({t: 'modStatus', state: 'ready', percent: 100, missingFiles: 0, missingBytes: 0});
				if (onModPromptChanged != null) onModPromptChanged();
				if (onSongPreviewReady != null) onSongPreviewReady();
				tryLaunchPendingPassiveMatch();
				return;
			}
		}
		currentManifest = manifest;

		if (realManifestCount == 0)
		{
			if (!isPassiveSpectator())
			{
				if (isBase)
				{
					sendJson({t: 'modStatus', state: 'missing_base', percent: 0});
				}
				else
				{
					var rep = 'Song provider sent an empty file list for "$modTitle" (song "$song" [$diff]).\n\nRe-select the song from Freeplay or verify that the Host has the mod files intact.';
					sendJson({t: 'modStatus', state: 'error', percent: 0});
					reportDetailedError('Empty Mod Manifest ("$modTitle")', rep);
				}
			}
			if (onModPromptChanged != null) onModPromptChanged();
			return;
		}

		#if sys
		_diffInFlight = true;
		var _diffT0:Float = haxe.Timer.stamp();
		OnlineModSync.diffManifestAsync(modFolder, songPath, manifest, isTempCache, streamOpt, function(diffRes)
		{
			if (myEpoch != _manifestEpoch) return;
			_diffInFlight = false;
			backend.DebugTrace.code('ONL:MANIFEST_DIFF', 'mod=' + modFolder + ' song=' + song + ' total=' + manifest.length + ' miss=' + diffRes.missing.length + ' missB=' + diffRes.missingBytes + ' dt=' + Math.round((haxe.Timer.stamp() - _diffT0) * 1000) + 'ms');
			if (!connected || room == null || isSongProvider()) return;
			try
			{
			matchStrictCache = diffRes.requireStrictCache;
			var effTemp = isTempCache || diffRes.requireStrictCache;

			var parts:Array<String> = [];
			if (diffRes.alteredScripts > 0) parts.push('${diffRes.alteredScripts} script(s)');
			if (diffRes.alteredChars > 0) parts.push('${diffRes.alteredChars} char/anim(s)');
			if (diffRes.alteredSprites > 0) parts.push('${diffRes.alteredSprites} sprite(s)');
			if (diffRes.extraScripts > 0) parts.push('${diffRes.extraScripts} extra local script(s)');
			var altSummary:String = parts.length > 0 ? ('Integrity mismatch: ' + parts.join(', ') + ' differ -> syncing exact Host version into isolated cache.') : '';

			var passiveHasLocalPerm = isPassiveSpectator() && !isBase && modFolder.length > 0
				&& hasSongInRoot(mobile.StorageUtil.getModsDirectory() + modFolder + '/', songPath, song);
			if (!isBase && diffRes.missing.length > 0 && incomingChartHash.length == 64 && !diffRes.requireStrictCache)
			{
				var hashHit = online.competitive.ChartHasher.findLocalChartByHash(incomingChartHash);
				if (hashHit != null && hashHit.modFolder.length > 0 && hashHit.modFolder != modFolder && !inMatch)
					pushLocalSystemChat('Matching chart found in mods/${hashHit.modFolder}/ — still syncing exact host mod files to avoid missing assets.');
			}
			if (diffRes.missing.length == 0 || passiveHasLocalPerm)
			{
				if (passiveHasLocalPerm && diffRes.missing.length > 0)
					matchStrictCache = false;
				if (!effTemp || passiveHasLocalPerm) OnlineModSync.ensureModRegisteredAndEnabled(modFolder);
				if (!isPassiveSpectator() && !inMatch && altSummary.length > 0) pushLocalSystemChat(altSummary);
				if (!isPassiveSpectator())
					sendJson({t: 'modStatus', state: 'ready', percent: 100, missingFiles: 0, missingBytes: 0});
				if (!inMatch && onSongPreviewReady != null) onSongPreviewReady();
				tryLaunchPendingPassiveMatch();
			}
			else if (isPassiveSpectator())
			{
				// background download for passive spectator
				var autoPrompt:PendingModPrompt = {
					modFolder: modFolder,
					modTitle: modTitle,
					song: song,
					missingIndices: diffRes.missing,
					missingBytes: diffRes.missingBytes,
					totalManifestFiles: manifest.length,
					isTemporaryCache: effTemp,
					streamOptimized: streamOpt,
					streamOptExtreme: streamExt,
					alteredCount: 0,
					alteredSummary: '',
					requireStrictCache: diffRes.requireStrictCache
				};
				_lastCancelledPrompt = autoPrompt;
				_lastGuestDiffMeta = {modFolder: modFolder, songPath: songPath, isTemp: effTemp, streamOpt: streamOpt, streamExt: streamExt};
				_lastRequestedIndices = diffRes.missing.copy();
				_lastRequestedBytes = diffRes.missingBytes;
				_lastRequestedIsTemp = effTemp;
				_lastRequestedIsOpt = streamOpt;
				pendingModPrompt = null;
				sendJson({t: 'modRequest', files: diffRes.missing, dropReuse: true});
			}
			else
			{
				if (!inMatch && altSummary.length > 0) pushLocalSystemChat(altSummary);
				// Only show the non-intrusive mirror vs P2P prompt when the mod has a valid GameBanana link.
				// Otherwise preserve existing zero-friction auto-P2P behavior.
				var autoPrompt:PendingModPrompt = {
					modFolder: modFolder,
					modTitle: modTitle,
					song: song,
					missingIndices: diffRes.missing,
					missingBytes: diffRes.missingBytes,
					totalManifestFiles: manifest.length,
					isTemporaryCache: effTemp,
					streamOptimized: streamOpt,
					streamOptExtreme: streamExt,
					alteredCount: diffRes.alteredCount + diffRes.extraScripts,
					alteredSummary: altSummary,
					requireStrictCache: diffRes.requireStrictCache,
					mirrorUrl: mirrorUrl,
					mirrorDlUrl: mirrorDlUrl,
					chartHash: incomingChartHash
				};
				_lastCancelledPrompt = autoPrompt;
				_lastGuestDiffMeta = {modFolder: modFolder, songPath: songPath, isTemp: effTemp, streamOpt: streamOpt, streamExt: streamExt};
				var manTotB = 0.0;
				for (me in manifest) if (me != null && me.s > 0) manTotB += me.s;
				var initPct:Int = (manTotB > 0 && manTotB > diffRes.missingBytes)
					? Std.int(Math.min(99, Math.round(((manTotB - diffRes.missingBytes) / manTotB) * 100)))
					: 0;
				_lastRequestedIndices = diffRes.missing.copy();
				_lastRequestedBytes = diffRes.missingBytes;
				_lastRequestedIsTemp = effTemp;
				_lastRequestedIsOpt = streamOpt;
				// Always start direct transfer into isolated modsCache/<mod>/ so mods/ stays clean.
				// When the selected mod carries a link, also show the non-blocking "Download Full Mod?" prompt concurrently.
				pendingModPrompt = null;
				sendJson({
					t: 'modStatus',
					state: 'downloading',
					percent: initPct,
					missingFiles: diffRes.missing.length,
					missingBytes: diffRes.missingBytes
				});
				sendJson({t: 'modRequest', files: diffRes.missing, dropReuse: true});
				if (!inMatch && !isBase && mirrorUrl.length > 0 && room != null)
				{
					var fmKey = room.id + '|' + modFolder + '|' + mirrorUrl;
					if (!_dismissedFullModKeys.exists(fmKey))
					{
						var hostRaw = online.mods.GameBananaClient.getUrlHost(mirrorUrl);
						fullModPrompt = {
							modFolder: modFolder,
							modTitle: modTitle,
							mirrorUrl: mirrorUrl,
							mirrorDlUrl: mirrorDlUrl,
							trusted: online.mods.GameBananaClient.isTrustedModHostUrl(mirrorUrl),
							hostLabel: online.mods.GameBananaClient.getMirrorHostLabel(mirrorUrl),
							rawHost: hostRaw
						};
						if (onFullModPromptChanged != null) onFullModPromptChanged();
					}
				}
			}
			if (onModPromptChanged != null) onModPromptChanged();
			}
			catch (e:Dynamic)
			{
				trace('[OnlineManager] handleIncomingManifest onDone error: $e');
				_syncFailureNotice = backend.Language.getPhrase('online_sync_failed_short', 'Sync failed - tap Retry.');
				if (!isPassiveSpectator())
					sendJson({t: 'modStatus', state: 'error', percent: 0});
				if (onSyncNotice != null) onSyncNotice(_syncFailureNotice);
				if (onRoomUpdated != null) onRoomUpdated();
			}
		}, streamExt, mirrorUrl);
		#end
	}

	#if sys
	static var _dropDlMutex:sys.thread.Mutex = new sys.thread.Mutex();
	static var _dropDlQueue:Array<{tid:String, url:String, partIdx:Int, totalParts:Int, stream:Bool}> = [];
	static var _dropCancelledTids:Map<String, Bool> = new Map();
	static var _dropDlWorkersActive:Int = 0;
	static inline final MAX_DROP_DL_WORKERS:Int = 3;
	static var _cloudDropWatchdogGraceUntil:Float = 0.0;
	static var _dropInFlightParts:Map<String, {
		expected:Int,
		done:Int,
		uploadDoneSeen:Bool,
		nextFeedIdx:Int,
		feeding:Bool,
		ready:Map<Int, Array<Bytes>>,
		activeBytes:Map<Int, Int>,
		doneBytes:Float,
		startedAt:Float
	}> = new Map();

	static function completeGuestUploadNoticeNow(doneTidNotice:String)
	{
		var snapBefore = OnlineModSync.getProgressSnapshot();
		var wasCloud = (snapBefore.transport == 'DROP');
		var dlMod:String = (snapBefore.modFolder != null && snapBefore.modFolder.length > 0) ? snapBefore.modFolder : (room != null ? room.modFolder : '');
		var dlSong:String = (room != null && room.song != null) ? room.song : '';
		var dlMb = snapBefore.bytesDone / 1048576.0;
		var dlKbps = snapBefore.speedBps / 1024.0;
		OnlineModSync.onGuestUploadDoneNotice(doneTidNotice, function(doneTid:String)
		{
			var missCnt:Int = OnlineModSync.lastDownloadMissingCount;
			if (missCnt > 0)
			{
				var missSample:String = OnlineModSync.lastDownloadSampleMissing;
				OnlineModSync.addTransferLog('[Net] Descarga incompleta ($dlMod): faltan $missCnt arch. ($missSample)', true);
				sendJson({t: 'modComplete', transferId: doneTid});
				if (!isPassiveSpectator() && _guestRetryAttempts < OnlineCloudDrop.dynamicGuestRetryLimit && connected && room != null && !inMatch)
				{
					_guestRetryAttempts++;
					var rEpoch = _manifestEpoch;
					var retryDelaySec:Float = Math.max(0.2, OnlineCloudDrop.dynamicGuestRetryDelayMs / 1000.0);
					sys.thread.Thread.create(function()
					{
						Sys.sleep(retryDelaySec);
						runOnMain(function()
						{
							if (rEpoch == _manifestEpoch && connected && room != null && !inMatch && !isSongProvider())
								requestSongResync(true);
						});
					});
				}
				else
				{
					_syncFailureNotice = backend.Language.getPhrase('online_sync_failed_short', 'Sync failed - tap Retry.');
					if (!isPassiveSpectator())
						sendJson({t: 'modStatus', state: 'error', percent: 0});
					if (onSyncNotice != null) onSyncNotice(_syncFailureNotice);
				}
				if (onRoomUpdated != null) onRoomUpdated();
				return;
			}
			if (wasCloud)
			{
				_usedCloudDropThisSession = true;
				OnlineModSync.addTransferLog('[Net] Guest Cloud Drop OK: $dlMod (${OnlineModSync.formatBytes(snapBefore.bytesDone)})');
				recordNetMetric('cloud_ok', {
					role: 'guest',
					mod: dlMod,
					song: dlSong,
					mb: dlMb,
					kbps: dlKbps
				});
			}
			else if (snapBefore.transport == 'P2P')
			{
				OnlineModSync.addTransferLog('[Net] Guest P2P OK: $dlMod (${OnlineModSync.formatBytes(snapBefore.bytesDone)})${_usedCloudDropThisSession ? " [P2P-DESPUES-DE-CLOUD]" : ""}');
				recordNetMetric('p2p_ok', {
					role: 'guest',
					mod: dlMod,
					song: dlSong,
					mb: dlMb,
					kbps: dlKbps,
					afterCloud: _usedCloudDropThisSession
				});
				_usedCloudDropThisSession = false;
			}
			_lastCancelledPrompt = null;
			_guestRetryAttempts = 0;
			_p2pRetryCount = 0;
			pendingModPrompt = null;
			sendJson({t: 'modComplete', transferId: doneTid});
			if (!isPassiveSpectator())
				sendJson({t: 'modStatus', state: 'ready', percent: 100});
			if (onRoomUpdated != null) onRoomUpdated();
			if (!inMatch && onSongPreviewReady != null) onSongPreviewReady();
			tryLaunchPendingPassiveMatch();
		});
	}

	static function hasActiveCloudDropDownloads():Bool
	{
		_dropDlMutex.acquire();
		var active = (_dropDlWorkersActive > 0) || _dropDlQueue.length > 0;
		_dropDlMutex.release();
		return active;
	}

	static function isCloudDropTransferInFlight(tid:String):Bool
	{
		if (tid == null || tid.length == 0) return false;
		var inFlight = false;
		_dropDlMutex.acquire();
		if (_dropInFlightParts.exists(tid))
		{
			var st = _dropInFlightParts.get(tid);
			if (st != null && (st.expected <= 0 || st.done < st.expected))
				inFlight = true;
		}
		if (!inFlight)
		{
			for (q in _dropDlQueue)
				if (q.tid == tid) { inFlight = true; break; }
		}
		_dropDlMutex.release();
		return inFlight;
	}

	static function markCloudDropUploadDoneNotice(tid:String)
	{
		if (tid == null || tid.length == 0) return;
		var readyToFinalize = false;
		_dropDlMutex.acquire();
		var st = _dropInFlightParts.get(tid);
		if (st != null)
		{
			st.uploadDoneSeen = true;
			var hasQueued = false;
			for (q in _dropDlQueue) if (q.tid == tid) { hasQueued = true; break; }
			var hasBuffered = false;
			for (_ in st.ready.keys()) { hasBuffered = true; break; }
			if (!hasQueued && !hasBuffered && !st.feeding && st.expected > 0 && st.done >= st.expected)
			{
				_dropInFlightParts.remove(tid);
				readyToFinalize = true;
			}
		}
		else
		{
			readyToFinalize = true;
		}
		_dropDlMutex.release();
		if (readyToFinalize)
			completeGuestUploadNoticeNow(tid);
	}

	static function clearCloudDropQueue(?onlyTid:String = '')
	{
		_dropDlMutex.acquire();
		if (onlyTid != null && onlyTid.length > 0)
		{
			_dropCancelledTids.set(onlyTid, true);
			_dropInFlightParts.remove(onlyTid);
			_dropDlQueue = _dropDlQueue.filter(function(q) return q.tid != onlyTid);
		}
		else
		{
			for (q in _dropDlQueue) _dropCancelledTids.set(q.tid, true);
			_dropInFlightParts.clear();
			_dropDlQueue = [];
			_cloudDropWatchdogGraceUntil = 0.0;
			_hostDropMeta.clear();
			_hostDropCachedKeyByTid.clear();
			_dropUsedSrcTid.clear();
		}
		_dropDlMutex.release();
	}

	static function isCloudDropCancelled(tid:String):Bool
	{
		if (!connected || room == null) return true;
		_dropDlMutex.acquire();
		var c = _dropCancelledTids.exists(tid);
		_dropDlMutex.release();
		return c;
	}

	static function flushReadyDropParts(tid:String)
	{
		var shouldFinalize = false;
		while (true)
		{
			if (isCloudDropCancelled(tid)) return;
			_dropDlMutex.acquire();
			var st = _dropInFlightParts.get(tid);
			if (st == null || st.feeding)
			{
				_dropDlMutex.release();
				return;
			}
			var frames = st.ready.get(st.nextFeedIdx);
			if (frames == null)
			{
				_dropDlMutex.release();
				return;
			}
			st.ready.remove(st.nextFeedIdx);
			st.feeding = true;
			_dropDlMutex.release();

			for (pkt in frames)
			{
				if (isCloudDropCancelled(tid)) break;
				handleBinaryMessage(pkt);
			}

			_dropDlMutex.acquire();
			var stAfter = _dropInFlightParts.get(tid);
			if (stAfter != null)
			{
				stAfter.feeding = false;
				stAfter.nextFeedIdx++;
				stAfter.done++;
				var moreQueued = false;
				for (q in _dropDlQueue) if (q.tid == tid) { moreQueued = true; break; }
				var moreReady = false;
				for (_ in stAfter.ready.keys()) { moreReady = true; break; }
				if (!moreQueued && !moreReady && stAfter.expected > 0 && stAfter.done >= stAfter.expected)
				{
					shouldFinalize = stAfter.uploadDoneSeen;
					_dropInFlightParts.remove(tid);
					_dropDlMutex.release();
					break;
				}
			}
			_dropDlMutex.release();
		}
		if (shouldFinalize)
		{
			var finTid = tid;
			runOnMain(function()
			{
				if (connected) completeGuestUploadNoticeNow(finTid);
			});
		}
	}

	static function spawnCloudDropWorker()
	{
		sys.thread.Thread.create(function()
		{
			while (true)
			{
				_dropDlMutex.acquire();
				var job = _dropDlQueue.length > 0 ? _dropDlQueue.shift() : null;
				if (job == null)
				{
					_dropDlWorkersActive--;
					_dropDlMutex.release();
					return;
				}
				var stInit = _dropInFlightParts.get(job.tid);
				var readyCount = 0;
				if (stInit != null)
				{
					for (_ in stInit.ready.keys()) readyCount++;
				}
				var needThrottle = (!job.stream && stInit != null && job.partIdx != stInit.nextFeedIdx && readyCount >= 4);
				if (needThrottle)
				{
					_dropDlQueue.unshift(job);
					_dropDlMutex.release();
					Sys.sleep(0.06);
					continue;
				}
				var streamDirect = false;
				if (stInit != null && !stInit.feeding && (job.stream || job.partIdx == stInit.nextFeedIdx))
				{
					stInit.feeding = true;
					streamDirect = true;
				}
				_dropDlMutex.release();

				if (isCloudDropCancelled(job.tid))
				{
					if (streamDirect)
					{
						_dropDlMutex.acquire();
						var stC = _dropInFlightParts.get(job.tid);
						if (stC != null) stC.feeding = false;
						_dropDlMutex.release();
					}
					continue;
				}

				var pLabel = 'Part ${job.partIdx + 1}' + (job.totalParts > 0 ? '/${job.totalParts}' : '');
				var pStart = Sys.time();
				var dlBytes = 0;
				var outErr = {err: ''};
				var okDl = false;
				var bufferedFrames:Array<Bytes> = streamDirect ? null : [];
				var fedFramesRef = {count: 0};

				var maxDlRetries:Int = OnlineCloudDrop.dynamicDropDlRetries;
				for (attempt in 0...maxDlRetries)
				{
					if (isCloudDropCancelled(job.tid)) break;
					outErr.err = '';
					if (!streamDirect && bufferedFrames != null)
					{
						bufferedFrames = [];
						fedFramesRef.count = 0;
					}
					okDl = OnlineCloudDrop.downloadAndFeed(job.url, function(pkt:Bytes)
					{
						if (streamDirect)
							handleBinaryMessage(pkt);
						else
							bufferedFrames.push(pkt);
					}, function() return isCloudDropCancelled(job.tid),
					function(readBytes:Int, totalBytes:Int)
					{
						dlBytes = readBytes;
						_cloudDropWatchdogGraceUntil = (localMonotonicMs() / 1000.0) + 90.0;
						var aggBytes:Float = readBytes;
						var dt = Math.max(0.05, Sys.time() - pStart);
						_dropDlMutex.acquire();
						var stP = _dropInFlightParts.get(job.tid);
						if (stP != null)
						{
							stP.activeBytes.set(job.partIdx, readBytes);
							aggBytes = stP.doneBytes;
							for (v in stP.activeBytes) aggBytes += v;
							dt = Math.max(0.05, Sys.time() - stP.startedAt);
						}
						_dropDlMutex.release();
						var bps = aggBytes / dt;
						var pctPart = totalBytes > 0 ? Std.int(Math.min(99, Math.round((readBytes / totalBytes) * 100))) : 0;
						var lbl = (job.stream ? 'Server' : 'Cloud: $pLabel') + (totalBytes > 0 ? ' ($pctPart%)' : '');
						OnlineModSync.updateGuestDownloadHttpProgress(job.tid, lbl, bps);
					}, outErr, fedFramesRef);
					if (okDl || isCloudDropCancelled(job.tid)) break;
					OnlineModSync.addTransferLog('Cloud Drop $pLabel intento ${attempt + 1}/4 fallo (${outErr.err}), reintentando...', true);
					Sys.sleep(attempt == 0 ? 0.50 : (attempt == 1 ? 1.20 : 2.50));
				}

				if (okDl)
				{
					var sec = Math.max(0.05, Sys.time() - pStart);
					var bps = dlBytes / sec;
					OnlineModSync.addTransferLog('Cloud Drop descarga $pLabel OK: ${OnlineModSync.formatBytes(dlBytes)} en ${Math.round(sec * 10) / 10}s (${OnlineModSync.formatBytes(bps)}/s)');
					var shouldFinalize = false;
					_dropDlMutex.acquire();
					var stDone = _dropInFlightParts.get(job.tid);
					if (stDone != null)
					{
						stDone.activeBytes.remove(job.partIdx);
						stDone.doneBytes += dlBytes;
						if (job.totalParts > 0 && job.totalParts > stDone.expected)
							stDone.expected = job.totalParts;
						if (streamDirect)
						{
							stDone.feeding = false;
							stDone.nextFeedIdx++;
							stDone.done++;
							var moreQueued = false;
							for (q in _dropDlQueue) if (q.tid == job.tid) { moreQueued = true; break; }
							var moreReady = false;
							for (_ in stDone.ready.keys()) { moreReady = true; break; }
							if (!moreQueued && !moreReady && stDone.expected > 0 && stDone.done >= stDone.expected)
							{
								shouldFinalize = stDone.uploadDoneSeen;
								_dropInFlightParts.remove(job.tid);
							}
						}
						else
						{
							stDone.ready.set(job.partIdx, bufferedFrames);
						}
					}
					_dropDlMutex.release();
					if (shouldFinalize)
					{
						var finTid = job.tid;
						runOnMain(function()
						{
							if (connected) completeGuestUploadNoticeNow(finTid);
						});
					}
					else
					{
						flushReadyDropParts(job.tid);
					}
				}
				else
				{
					_dropDlMutex.acquire();
					var stFail = _dropInFlightParts.get(job.tid);
					if (stFail != null)
					{
						stFail.activeBytes.remove(job.partIdx);
						if (streamDirect) stFail.feeding = false;
					}
					_dropDlMutex.release();
					if (!isCloudDropCancelled(job.tid))
					{
						var failedTid = job.tid;
						var failedHost = OnlineCloudDrop.extractHostKey(job.url);
						var errDetail = outErr.err.length > 0 ? outErr.err : OnlineCloudDrop.lastError;
						if (errDetail.length == 0) errDetail = 'unknown network error';
						OnlineModSync.addTransferLog('Cloud Drop descarga fallo ($pLabel): $errDetail', true);
						clearCloudDropQueue(failedTid);
						runOnMain(function()
						{
							recordNetMetric('cloud_failed', {
								role: 'guest',
								mod: room != null ? room.modFolder : '',
								song: room != null ? room.song : '',
								reason: '$pLabel: $errDetail'
							});
							var wasCachedSrc = _dropUsedSrcTid.exists(failedTid);
							_dropUsedSrcTid.remove(failedTid);
							var reasonTag = (failedHost.length > 0) ? ('drop_failed:' + failedHost) : 'drop_failed';
							if (connected) sendJson({t: 'modCancel', transferId: failedTid, reason: reasonTag});
							if (wasCachedSrc && connected && room != null && !isSongProvider() && _lastRequestedIndices != null && _lastRequestedIndices.length > 0)
							{
								var retryFiles = _lastRequestedIndices.copy();
								var myEpoch = _manifestEpoch;
								OnlineModSync.addTransferLog('[Net] Cloud Drop cache expirado en descarga — solicitando paquete fresco...');
								sys.thread.Thread.create(function()
								{
									Sys.sleep(0.3);
									runOnMain(function()
									{
										if (myEpoch == _manifestEpoch && connected && room != null && !isSongProvider() && !inMatch)
											sendJson({t: 'modRequest', files: retryFiles, dropReuse: false});
									});
								});
							}
							else
							{
								pushLocalSystemChat('[Net] Cloud Drop fallo ($pLabel): $errDetail');
							}
							if (onRoomUpdated != null) onRoomUpdated();
						});
					}
				}
			}
		});
	}

	static function enqueueCloudDropDownload(tid:String, dropUrl:String, partIdx:Int = 0, totalParts:Int = 0, isStream:Bool = false)
	{
		_dropDlMutex.acquire();
		_dropCancelledTids.remove(tid);
		var st = _dropInFlightParts.get(tid);
		if (st == null)
		{
			st = {
				expected: totalParts > 0 ? totalParts : 0,
				done: 0,
				uploadDoneSeen: false,
				nextFeedIdx: partIdx,
				feeding: false,
				ready: new Map(),
				activeBytes: new Map(),
				doneBytes: 0.0,
				startedAt: Sys.time()
			};
			_dropInFlightParts.set(tid, st);
		}
		else
		{
			if (totalParts > 0 && totalParts > st.expected)
				st.expected = totalParts;
			if (st.done == 0 && !st.feeding && partIdx < st.nextFeedIdx)
				st.nextFeedIdx = partIdx;
		}
		_dropDlQueue.push({tid: tid, url: dropUrl, partIdx: partIdx, totalParts: totalParts, stream: isStream});
		_dropDlQueue.sort(function(a, b) return a.partIdx - b.partIdx);
		var maxWorkers = isStream ? 1 : OnlineCloudDrop.dynamicDropDlWorkers;
		var toSpawn = 0;
		while ((_dropDlWorkersActive + toSpawn) < maxWorkers && (toSpawn < _dropDlQueue.length))
			toSpawn++;
		_dropDlWorkersActive += toSpawn;
		_dropDlMutex.release();
		for (_ in 0...toSpawn)
			spawnCloudDropWorker();
	}

	static function startGuestP2PSession(tid:String, dlIsGuestSeed:Bool, ?initialPeerEps:Array<OnlineP2PTransfer.P2PEndpoint>)
	{
		var localIps:Array<String> = [];
		try
		{
			for (iface in LanDiscovery.getLocalInterfaces(false))
			{
				if (iface != null && iface.ip != null && iface.ip.length > 0)
					localIps.push(iface.ip);
			}
		}
		catch (_:Dynamic) {}

		var dlStartT = Sys.time();
		OnlineModSync.addTransferLog('Guest esperando transporte ($tid${dlIsGuestSeed ? ", P2P-assist" : ""}): ${_lastRequestedIndices.length} archivos (${OnlineModSync.formatBytes(_lastRequestedBytes)})');
		OnlineP2PTransfer.startSession(tid, false, localIps,
			function(eps)
			{
				runOnMain(function()
				{
					if (connected)
						sendJson({t: 'p2pOffer', transferId: tid, endpoints: eps});
				});
			},
			function(ok, sess)
			{
				runOnMain(function()
				{
					if (ok)
					{
						var hsMs = Math.round((Sys.time() - dlStartT) * 1000);
						var d = sess != null ? sess.getDiagnosticSummary() : '';
						OnlineModSync.addTransferLog('Guest P2P conectado (${hsMs}ms${dlIsGuestSeed ? ", assist" : ""} | $d)');
						OnlineModSync.setTransferTransport(tid, 'P2P');
					}
					else if (dlIsGuestSeed)
					{
						var d = sess != null ? sess.getDiagnosticSummary() : '';
						_activeDownloadIsGuestSeed = false;
						OnlineP2PTransfer.cancelSession(tid);
						OnlineModSync.addTransferLog('[Swarm] Guest P2P con seeder fallo ($d) -> cambiando a Host directo');
						if (connected) sendJson({t: 'modSeedFallback', transferId: tid, reason: 'guest_p2p_fail'});
					}
					else
					{
						var d = sess != null ? sess.getDiagnosticSummary() : '';
						OnlineModSync.addTransferLog('Guest P2P fallback ($d) -> requesting seeder failover / Cloud Drop');
						recordNetMetric('p2p_fallback_cloud', {
							role: 'guest',
							mod: room != null ? room.modFolder : '',
							song: room != null ? room.song : '',
							diag: d
						});
						recordTransferDiag('transfer_guest', 'Guest P2P fallback ($d)',
							'role=guest | tid=$tid | mod=${room != null ? room.modFolder : ""} | lan=$isLanMode | diag=$d');
						if (connected) sendJson({t: 'p2pFallback', transferId: tid});
						_cloudDropWatchdogGraceUntil = (localMonotonicMs() / 1000.0) + 95.0;
						OnlineP2PTransfer.cancelSession(tid);
						OnlineModSync.setTransferTransport(tid, 'DROP');
					}
					if (onRoomUpdated != null) onRoomUpdated();
				});
			},
			function(pkt:Bytes)
			{
				handleBinaryMessage(pkt);
			}
		);
		if (initialPeerEps != null && initialPeerEps.length > 0)
			OnlineP2PTransfer.onPeerEndpoints(tid, initialPeerEps);
	}

	static function buildHostDropBucketKey(modF:String, streamOpt:Bool, streamExt:Bool):String
	{
		return (modF != null ? modF : '')
			+ '|' + (streamOpt ? '1' : '0')
			+ '|' + (streamExt ? '1' : '0')
			+ '|' + OnlineCloudDrop.dynamicPartBytes
			+ '|' + (OnlineCloudDrop.dynamicCompress ? '1' : '0')
			+ '|' + OnlineCloudDrop.getRelayOrigin();
	}

	static function buildDropFileKey(manifestSnap:Array<OnlineModSync.ModManifestEntry>, fi:Int):String
	{
		if (manifestSnap == null || fi < 0 || fi >= manifestSnap.length || manifestSnap[fi] == null) return '';
		var me = manifestSnap[fi];
		return fi + ':' + me.p + ':' + me.s + ':' + (me.c != null ? me.c : '');
	}

	static function buildDropFileSet(manifestSnap:Array<OnlineModSync.ModManifestEntry>, indices:Array<Int>):{map:Map<String, Bool>, count:Int, bytes:Float}
	{
		var m:Map<String, Bool> = new Map();
		var c = 0;
		var b = 0.0;
		if (manifestSnap != null && indices != null)
		{
			for (fi in indices)
			{
				var fk = buildDropFileKey(manifestSnap, fi);
				if (fk.length == 0 || m.exists(fk)) continue;
				m.set(fk, true);
				c++;
				var sz = manifestSnap[fi].s;
				if (sz > 0) b += sz;
			}
		}
		return {map: m, count: c, bytes: b};
	}

	static function bundleCoversRequest(fileSet:Map<String, Bool>, bundleCount:Int, bundleBytes:Float, reqKeys:Array<String>, reqBytes:Float):Bool
	{
		if (fileSet == null || reqKeys == null || reqKeys.length == 0 || bundleCount < reqKeys.length) return false;
		for (rk in reqKeys)
			if (!fileSet.exists(rk)) return false;
		if (bundleCount == reqKeys.length) return true;
		var maxBytes = Math.max(reqBytes * OnlineCloudDrop.dynamicDropSupersetMaxRatio, 10.0 * 1024.0 * 1024.0);
		return bundleBytes <= maxBytes;
	}

	static function removeHostDropUrlCacheEntry(bucket:String, srcTid:String):Void
	{
		var list = _hostDropUrlCache.get(bucket);
		if (list == null) return;
		var i = list.length - 1;
		while (i >= 0)
		{
			if (list[i] == null || list[i].srcTid == srcTid) list.splice(i, 1);
			i--;
		}
		if (list.length == 0) _hostDropUrlCache.remove(bucket);
	}

	static function storeHostDropUrlCache(bucket:String, srcTid:String, urls:Array<String>, totalParts:Int, totalBytes:Float, fileSet:Map<String, Bool>, fileCount:Int):Void
	{
		if (bucket == null || bucket.length == 0 || srcTid == null || srcTid.length == 0 || urls == null || totalParts <= 0 || urls.length != totalParts) return;
		var list = _hostDropUrlCache.get(bucket);
		if (list == null) { list = []; _hostDropUrlCache.set(bucket, list); }
		list.push({srcTid: srcTid, urls: urls.copy(), totalParts: totalParts, totalBytes: totalBytes, createdAt: Sys.time(), fileSet: fileSet, fileCount: fileCount});
		if (list.length > 8) list.shift();
		var totalEntries = 0;
		var oldestBucket = '';
		var oldestIdx = -1;
		var oldestAt = Math.POSITIVE_INFINITY;
		for (bk => arr in _hostDropUrlCache)
		{
			for (idx in 0...arr.length)
			{
				totalEntries++;
				if (arr[idx].createdAt < oldestAt) { oldestAt = arr[idx].createdAt; oldestBucket = bk; oldestIdx = idx; }
			}
		}
		if (totalEntries > 32 && oldestBucket.length > 0 && oldestIdx >= 0)
		{
			var oList = _hostDropUrlCache.get(oldestBucket);
			if (oList != null && oldestIdx < oList.length)
			{
				oList.splice(oldestIdx, 1);
				if (oList.length == 0) _hostDropUrlCache.remove(oldestBucket);
			}
		}
	}

	static function startHostCloudDropFallback(
		tid:String,
		modF:String,
		manifestSnap:Array<OnlineModSync.ModManifestEntry>,
		filesSnap:Array<Int>,
		streamOpt:Bool,
		streamExt:Bool,
		silent:Bool = false,
		?excludeHosts:Array<String> = null,
		retryNum:Int = 0,
		?onlyKey:String = null,
		?onEdgeOnlyFail:Void->Void = null,
		forceStore:Bool = false,
		dropReuse:Bool = false
	)
	{
		_dropDlMutex.acquire();
		_dropCancelledTids.remove(tid);
		_dropDlMutex.release();
		var estBytes:Float = 0.0;
		if (manifestSnap != null && filesSnap != null)
		{
			for (fi in filesSnap)
			{
				if (fi >= 0 && fi < manifestSnap.length && manifestSnap[fi] != null)
				{
					var sz = manifestSnap[fi].s;
					if (sz > 0) estBytes += sz;
					estBytes += 64.0;
				}
			}
		}
		// Cloudflare Free caps a single POST/PUT request body at 100 MB (100,000,000 bytes).
		// Keep progressive single-stream only up to 85 MiB (~89 MB); larger transfers use parted store uploads.
		var exceedsCfStreamCap:Bool = estBytes > (85.0 * 1024.0 * 1024.0);
		var wantProgressive:Bool = !forceStore
			&& !exceedsCfStreamCap
			&& onlyKey == 'server_edge'
			&& (OnlineCloudDrop.dynamicDropMode == 'progressive' || OnlineCloudDrop.dynamicDropMode == 'auto')
			&& OnlineCloudDrop.getRelayOrigin().length > 0;
		if (exceedsCfStreamCap && !forceStore && !silent && onlyKey == 'server_edge'
			&& (OnlineCloudDrop.dynamicDropMode == 'progressive' || OnlineCloudDrop.dynamicDropMode == 'auto'))
		{
			OnlineModSync.addTransferLog('[Server] Bundle estimado ${OnlineModSync.formatBytes(estBytes)} > 85 MiB -> usando partes (store) para evitar HTTP 413 de Cloudflare');
		}
		if (wantProgressive)
		{
			startHostProgressiveRelay(tid, modF, manifestSnap, filesSnap, streamOpt, streamExt, silent, excludeHosts, retryNum, onlyKey, onEdgeOnlyFail);
			return;
		}
		var exList:Array<String> = (excludeHosts != null) ? excludeHosts.copy() : [];
		var dropBucketKey:String = (onlyKey == 'server_edge' && !forceStore && exList.length == 0)
			? buildHostDropBucketKey(modF, streamOpt, streamExt) : '';
		var reqInfo = buildDropFileSet(manifestSnap, filesSnap);
		var reqFileKeys:Array<String> = [];
		for (rk => _ in reqInfo.map) reqFileKeys.push(rk);
		var reqRawBytes:Float = reqInfo.bytes;
		_hostDropMeta.set(tid, {
			modF: modF,
			manifest: manifestSnap,
			files: filesSnap,
			streamOpt: streamOpt,
			streamExt: streamExt,
			silent: silent,
			retries: retryNum,
			excluded: exList
		});
		if (dropReuse && OnlineCloudDrop.dynamicDropCacheReuse && OnlineCloudDrop.dynamicDropCacheTtlSec > 0 && dropBucketKey.length > 0 && _hostDropUrlCache.exists(dropBucketKey))
		{
			var bList = _hostDropUrlCache.get(dropBucketKey);
			var nowSec = Sys.time();
			var bestDrop:{srcTid:String, urls:Array<String>, totalParts:Int, totalBytes:Float, createdAt:Float, fileSet:Map<String, Bool>, fileCount:Int} = null;
			var bi = bList.length - 1;
			while (bi >= 0)
			{
				var cand = bList[bi];
				if (cand == null || (nowSec - cand.createdAt) >= OnlineCloudDrop.dynamicDropCacheTtlSec || cand.urls == null || cand.urls.length != cand.totalParts || cand.totalParts <= 0)
				{
					bList.splice(bi, 1);
					bi--;
					continue;
				}
				if (bundleCoversRequest(cand.fileSet, cand.fileCount, cand.totalBytes, reqFileKeys, reqRawBytes))
				{
					if (bestDrop == null || cand.fileCount < bestDrop.fileCount || (cand.fileCount == bestDrop.fileCount && cand.createdAt > bestDrop.createdAt))
						bestDrop = cand;
				}
				bi--;
			}
			if (bList.length == 0) _hostDropUrlCache.remove(dropBucketKey);
			if (bestDrop != null)
			{
				_hostDropCachedKeyByTid.set(tid, {bucket: dropBucketKey, srcTid: bestDrop.srcTid});
				if (!silent)
					OnlineModSync.addTransferLog('[Net] Cloud Drop cache HIT (${bestDrop.totalParts} partes, ${bestDrop.fileCount}/${reqFileKeys.length} arch, src=${bestDrop.srcTid}, 0 B re-subidos)');
				var reuseUrls = bestDrop.urls.copy();
				var reuseSrc = bestDrop.srcTid;
				var reuseTot = bestDrop.totalParts;
				runOnMain(function()
				{
					if (!connected || room == null || isCloudDropCancelled(tid)) return;
					for (i in 0...reuseTot)
					{
						sendJson({
							t: 'p2pDropUrl',
							transferId: tid,
							srcTid: reuseSrc,
							url: reuseUrls[i],
							partIdx: i,
							totalParts: reuseTot
						});
					}
					if (silent) _silentHostTids.remove(tid);
					sendJson({t: 'modComplete', transferId: tid});
					if (!silent && onRoomUpdated != null) onRoomUpdated();
				});
				return;
			}
		}
		var packFiles:Array<Int> = filesSnap;
		var packInfo = reqInfo;
		if (dropReuse && OnlineCloudDrop.dynamicDropCacheReuse && dropBucketKey.length > 0 && manifestSnap != null && manifestSnap.length > filesSnap.length && OnlineCloudDrop.dynamicDropFullBundleRatio > 0.0)
		{
			var fullBytes = 0.0;
			for (me in manifestSnap) if (me != null && me.s > 0) fullBytes += me.s;
			var maxPromoBytes = OnlineCloudDrop.dynamicCacheMaxMb * 1024.0 * 1024.0;
			if (fullBytes > 0 && fullBytes <= maxPromoBytes && reqRawBytes >= fullBytes * OnlineCloudDrop.dynamicDropFullBundleRatio)
			{
				var allIdx:Array<Int> = [];
				for (fi in 0...manifestSnap.length) allIdx.push(fi);
				packFiles = allIdx;
				packInfo = buildDropFileSet(manifestSnap, packFiles);
				if (!silent)
					OnlineModSync.addTransferLog('[Net] Cloud Drop full-song bundle (${packFiles.length} arch, ${OnlineModSync.formatBytes(packInfo.bytes)}) para reusar en toda la sala');
			}
		}
		var isCoalesceLeader = false;
		if (dropReuse && OnlineCloudDrop.dynamicDropCoalesce && OnlineCloudDrop.dynamicDropCacheReuse && dropBucketKey.length > 0)
		{
			_hostDropInFlightMutex.acquire();
			var flList = _hostDropInFlight.get(dropBucketKey);
			var matchedFlight:{leaderTid:String, totalBytes:Float, fileSet:Map<String, Bool>, fileCount:Int, waiters:Array<{tid:String, silent:Bool}>, emittedUrls:Array<{idx:Int, url:String, totalParts:Int}>} = null;
			if (flList != null)
			{
				for (fl in flList)
				{
					if (fl == null || fl.leaderTid == tid || isCloudDropCancelled(fl.leaderTid)) continue;
					if (bundleCoversRequest(fl.fileSet, fl.fileCount, fl.totalBytes, reqFileKeys, reqRawBytes))
					{
						if (matchedFlight == null || fl.fileCount < matchedFlight.fileCount) matchedFlight = fl;
					}
				}
			}
			if (matchedFlight != null)
			{
				matchedFlight.waiters.push({tid: tid, silent: silent});
				var alreadyUrls = matchedFlight.emittedUrls.copy();
				var leaderId = matchedFlight.leaderTid;
				_hostDropInFlightMutex.release();
				_hostDropCachedKeyByTid.set(tid, {bucket: dropBucketKey, srcTid: leaderId});
				if (!silent)
					OnlineModSync.addTransferLog('[Net] Cloud Drop coalesce HIT ($tid -> $leaderId, ${matchedFlight.fileCount}/${reqFileKeys.length} arch, 0 B extra)');
				runOnMain(function()
				{
					if (!connected || room == null || isCloudDropCancelled(tid)) return;
					for (item in alreadyUrls)
					{
						sendJson({
							t: 'p2pDropUrl',
							transferId: tid,
							srcTid: leaderId,
							url: item.url,
							partIdx: item.idx,
							totalParts: item.totalParts
						});
					}
				});
				return;
			}
			if (flList == null) { flList = []; _hostDropInFlight.set(dropBucketKey, flList); }
			flList.push({leaderTid: tid, totalBytes: packInfo.bytes, fileSet: packInfo.map, fileCount: packInfo.count, waiters: [], emittedUrls: []});
			isCoalesceLeader = true;
			_hostDropInFlightMutex.release();
		}
		function popCoalesceWaiters():Array<{tid:String, silent:Bool}>
		{
			if (!isCoalesceLeader || dropBucketKey.length == 0) return [];
			_hostDropInFlightMutex.acquire();
			var flList = _hostDropInFlight.get(dropBucketKey);
			var out:Array<{tid:String, silent:Bool}> = [];
			if (flList != null)
			{
				var fi = flList.length - 1;
				while (fi >= 0)
				{
					if (flList[fi] != null && flList[fi].leaderTid == tid)
					{
						out = flList[fi].waiters.copy();
						flList.splice(fi, 1);
					}
					fi--;
				}
				if (flList.length == 0) _hostDropInFlight.remove(dropBucketKey);
			}
			_hostDropInFlightMutex.release();
			isCoalesceLeader = false;
			return out;
		}
		var tmpDir = mobile.StorageUtil.getModsCacheDirectory() + '.drop_tmp';
		try { if (!sys.FileSystem.exists(tmpDir)) sys.FileSystem.createDirectory(tmpDir); } catch (_:Dynamic) {}

		var dropStartT = Sys.time();
		var partPaths:Array<String> = [];
		var partSizes:Array<Int> = [];
		var partDoneBytes:Array<Float> = [];
		var totalPackedBytes = 0;
		var curPartIdx = 0;
		var curOut:sys.io.FileOutput = null;
		var curBytes = 0;
		var lenBuf = Bytes.alloc(4);
		var uploadLock = new sys.thread.Mutex();
		var uploadQueue:Array<{path:String, idx:Int, size:Int}> = [];
		var uploadedUrls:Map<Int, String> = new Map();
		var savedPartUrls:Array<String> = [];
		var nextUrlToSend = 0;
		var partsUploaded = 0;
		var uploadWorkersRunning = 0;
		var packingDone = false;
		var uploadFailed = false;
		var uploadErrDetail = '';
		var lastUiUpdate = 0.0;
		var lastHostRelayAt = 0.0;
		var maxHostDropPct = 0;

		function tryFlushUrlsOrdered()
		{
			var totalPartsKnown = packingDone ? partPaths.length : 0;
			var toEmit:Array<{idx:Int, url:String}> = [];
			while (uploadedUrls.exists(nextUrlToSend))
			{
				var uEmit = uploadedUrls.get(nextUrlToSend);
				savedPartUrls.push(uEmit);
				toEmit.push({idx: nextUrlToSend, url: uEmit});
				uploadedUrls.remove(nextUrlToSend);
				nextUrlToSend++;
			}
			if (toEmit.length > 0)
			{
				runOnMain(function()
				{
					if (!connected || room == null) return;
					var leaderAlive = !isCloudDropCancelled(tid);
					if (leaderAlive)
					{
						for (item in toEmit)
						{
							sendJson({
								t: 'p2pDropUrl',
								transferId: tid,
								url: item.url,
								partIdx: item.idx,
								totalParts: totalPartsKnown
							});
						}
					}
					if (isCoalesceLeader && dropBucketKey.length > 0)
					{
						_hostDropInFlightMutex.acquire();
						var flList = _hostDropInFlight.get(dropBucketKey);
						var wSnap:Array<{tid:String, silent:Bool}> = [];
						if (flList != null)
						{
							for (fl in flList)
							{
								if (fl != null && fl.leaderTid == tid)
								{
									for (item in toEmit)
										fl.emittedUrls.push({idx: item.idx, url: item.url, totalParts: totalPartsKnown});
									wSnap = fl.waiters.copy();
									break;
								}
							}
						}
						_hostDropInFlightMutex.release();
						for (w in wSnap)
						{
							if (isCloudDropCancelled(w.tid)) continue;
							for (item in toEmit)
							{
								sendJson({
									t: 'p2pDropUrl',
									transferId: w.tid,
									srcTid: tid,
									url: item.url,
									partIdx: item.idx,
									totalParts: totalPartsKnown
								});
							}
						}
					}
				});
			}
		}

		function updateHostDropUi(force:Bool = false)
		{
			if (silent) return;
			var nowT = Sys.time();
			var progIntervalSec:Float = Math.max(0.05, OnlineCloudDrop.dynamicProgressMs / 1000.0);
			if (!force && (nowT - lastUiUpdate) < progIntervalSec) return;
			lastUiUpdate = nowT;
			var doneSum = 0.0;
			for (b in partDoneBytes) doneSum += b;
			var tot = totalPackedBytes > 0 ? totalPackedBytes : 1;
			var rawPct = packingDone ? Std.int(Math.min(99, Math.round((doneSum / tot) * 100))) : Std.int(Math.min(85, Math.round((doneSum / tot) * 85)));
			if (rawPct > maxHostDropPct) maxHostDropPct = rawPct;
			var pct = maxHostDropPct;
			var dt = Math.max(0.1, nowT - dropStartT);
			var bps = doneSum / dt;
			var totalPartsLbl = partPaths.length;
			var curPartDisplay = Std.int(Math.min(totalPartsLbl, partsUploaded + 1));
			var lbl = 'Cloud: parte $curPartDisplay/$totalPartsLbl';
			OnlineModSync.setExternalUploadProgress(tid, modF, Std.int(doneSum), totalPackedBytes, bps, lbl, pct, 'DROP');
			if (force || (nowT - lastHostRelayAt) >= 0.35 || pct >= 99)
			{
				lastHostRelayAt = nowT;
				var rDone = Std.int(doneSum);
				var rTot = totalPackedBytes;
				var rBps = bps;
				var rLbl = lbl;
				var rPct = pct;
				runOnMain(function()
				{
					if (!connected || room == null) return;
					if (!isCloudDropCancelled(tid))
						sendJson({t: 'modHostProgress', transferId: tid, percent: rPct, bps: rBps, doneBytes: rDone, totalBytes: rTot, label: rLbl});
					if (isCoalesceLeader && dropBucketKey.length > 0)
					{
						_hostDropInFlightMutex.acquire();
						var flList = _hostDropInFlight.get(dropBucketKey);
						var ws:Array<{tid:String, silent:Bool}> = [];
						if (flList != null)
						{
							for (fl in flList)
								if (fl != null && fl.leaderTid == tid) { ws = fl.waiters.copy(); break; }
						}
						_hostDropInFlightMutex.release();
						for (w in ws)
							if (!isCloudDropCancelled(w.tid))
								sendJson({t: 'modHostProgress', transferId: w.tid, percent: rPct, bps: rBps, doneBytes: rDone, totalBytes: rTot, label: rLbl});
					}
				});
			}
		}

		function ensureUploadWorkers()
		{
			var maxWorkers:Int = OnlineCloudDrop.dynamicUploadConcurrency;
			while (uploadWorkersRunning < maxWorkers && uploadQueue.length > 0 && !uploadFailed)
			{
				uploadWorkersRunning++;
				sys.thread.Thread.create(function()
				{
					while (true)
					{
						uploadLock.acquire();
						if (uploadFailed || !connected || room == null || isCloudDropCancelled(tid) || uploadQueue.length == 0)
						{
							uploadWorkersRunning--;
							uploadLock.release();
							return;
						}
						var job = uploadQueue.shift();
						uploadLock.release();

						var pStart = Sys.time();
						var meta = {host: '', err: ''};
						var u = OnlineCloudDrop.uploadBundleFile(job.path, function(frac:Float)
						{
							uploadLock.acquire();
							if (job.idx >= 0 && job.idx < partDoneBytes.length)
								partDoneBytes[job.idx] = frac * job.size;
							updateHostDropUi(false);
							uploadLock.release();
						}, meta, exList, onlyKey, function() return isCloudDropCancelled(tid));
						try { if (sys.FileSystem.exists(job.path)) sys.FileSystem.deleteFile(job.path); } catch (_:Dynamic) {}

						var pSec = Math.max(0.05, Sys.time() - pStart);
						var pBps = job.size / pSec;

						uploadLock.acquire();
						if (u == null || u.length == 0)
						{
							uploadFailed = true;
							var cancelledNow = isCloudDropCancelled(tid) || meta.err == 'cancelled';
							if (!cancelledNow)
							{
								uploadErrDetail = meta.err.length > 0 ? meta.err : OnlineCloudDrop.lastError;
								if (!silent)
									OnlineModSync.addTransferLog('Cloud Drop subida Parte ${job.idx + 1} fallo: $uploadErrDetail', true);
							}
							uploadWorkersRunning--;
							uploadLock.release();
							return;
						}
						if (job.idx >= 0 && job.idx < partDoneBytes.length)
							partDoneBytes[job.idx] = job.size;
						partsUploaded++;
						if (!silent)
						{
							if (meta.err.length > 0)
								OnlineModSync.addTransferLog('Cloud Drop Parte ${job.idx + 1}: fallo previo (${meta.err}), fallback OK via ${meta.host}');
							OnlineModSync.addTransferLog('Cloud Drop subida Parte ${job.idx + 1} (${OnlineModSync.formatBytes(job.size)}) -> ${meta.host} OK en ${Math.round(pSec * 10) / 10}s (${OnlineModSync.formatBytes(pBps)}/s)');
						}
						uploadedUrls.set(job.idx, u);
						tryFlushUrlsOrdered();
						updateHostDropUi(true);
						uploadLock.release();
					}
				});
			}
		}

		// pipelined upload: as soon as a 16 MB part finishes packing, enqueue upload immediately
		function enqueuePartUpload(pPath:String, pIdx:Int, pSize:Int)
		{
			uploadLock.acquire();
			totalPackedBytes += pSize;
			while (partSizes.length <= pIdx) partSizes.push(0);
			while (partDoneBytes.length <= pIdx) partDoneBytes.push(0.0);
			partSizes[pIdx] = pSize;
			uploadQueue.push({path: pPath, idx: pIdx, size: pSize});
			ensureUploadWorkers();
			updateHostDropUi(true);
			uploadLock.release();
		}

		function openNextPart():Bool
		{
			if (curOut != null)
			{
				try { curOut.close(); } catch (_:Dynamic) {}
				curOut = null;
				if (partPaths.length > 0)
					enqueuePartUpload(partPaths[partPaths.length - 1], partPaths.length - 1, curBytes);
			}
			var pPath = '$tmpDir/${tid}_p${curPartIdx}.upak';
			curPartIdx++;
			try
			{
				curOut = sys.io.File.write(pPath, true);
				partPaths.push(pPath);
				curBytes = 0;
				return true;
			}
			catch (e:Dynamic)
			{
				if (!silent) OnlineModSync.addTransferLog('Error abriendo .upak: $e', true);
				return false;
			}
		}

		function cleanupParts()
		{
			uploadLock.acquire();
			uploadFailed = true;
			uploadQueue = [];
			uploadLock.release();
			var waitUntil = Sys.time() + 2.0;
			while (Sys.time() < waitUntil)
			{
				uploadLock.acquire();
				var active = uploadWorkersRunning;
				uploadLock.release();
				if (active <= 0) break;
				Sys.sleep(0.02);
			}
			if (curOut != null) { try { curOut.close(); } catch (_:Dynamic) {} curOut = null; }
			for (p in partPaths)
			{
				try { if (sys.FileSystem.exists(p)) sys.FileSystem.deleteFile(p); } catch (_:Dynamic) {}
			}
		}

		if (!openNextPart())
		{
			var ioWaiters = popCoalesceWaiters();
			_hostDropMeta.remove(tid);
			if (silent) _silentHostTids.remove(tid);
			else OnlineModSync.clearProgressIf(tid);
			if (connected)
			{
				sendJson({t: 'modCancel', transferId: tid, reason: 'drop_io_error'});
				for (w in ioWaiters)
				{
					_hostDropMeta.remove(w.tid);
					_hostDropCachedKeyByTid.remove(w.tid);
					if (w.silent) _silentHostTids.remove(w.tid);
					if (!isCloudDropCancelled(w.tid)) sendJson({t: 'modCancel', transferId: w.tid, reason: 'drop_io_error'});
				}
			}
			return;
		}

		OnlineModSync.startHostUpload(tid, modF, manifestSnap, packFiles, streamOpt, function(pkt:Bytes)
		{
			if (pkt == null) return true;
			// bypass TCP/WS sliding-window wait while packing chunks locally into.upak bundle
			OnlineModSync.onHostAck(tid, 999999999);
			if (curBytes > 0 && curBytes + 4 + pkt.length > OnlineCloudDrop.dynamicPartBytes)
			{
				if (!openNextPart()) return false;
			}
			if (curOut == null) return false;
			try
			{
				OnlineCloudDrop.writeU32BE(lenBuf, 0, pkt.length);
				curOut.writeFullBytes(lenBuf, 0, 4);
				curOut.writeFullBytes(pkt, 0, pkt.length);
				curBytes += 4 + pkt.length;
				return true;
			}
			catch (_:Dynamic) { return false; }
		}, function(doneTid:String, success:Bool)
		{
			if (curOut != null) { try { curOut.close(); } catch (_:Dynamic) {} curOut = null; }
			if (!success || partPaths.length == 0)
			{
				cleanupParts();
				var packWaiters = popCoalesceWaiters();
				_hostDropMeta.remove(doneTid);
				if (packWaiters.length > 0)
				{
					runOnMain(function()
					{
						for (w in packWaiters)
						{
							_hostDropMeta.remove(w.tid);
							_hostDropCachedKeyByTid.remove(w.tid);
							if (w.silent) _silentHostTids.remove(w.tid);
							if (connected && !isCloudDropCancelled(w.tid))
								sendJson({t: 'modCancel', transferId: w.tid, reason: 'drop_pack_failed'});
						}
					});
				}
				if (silent)
				{
					_silentHostTids.remove(doneTid);
					if (connected) sendJson({t: 'modCancel', transferId: doneTid, reason: 'drop_pack_failed'});
					return;
				}
				OnlineModSync.clearProgressIf(doneTid);
				OnlineModSync.addTransferLog('Cloud Drop empaquetado fallo ($doneTid)', true);
				if (connected) sendJson({t: 'modCancel', transferId: doneTid, reason: 'drop_pack_failed'});
				if (onRoomUpdated != null) onRoomUpdated();
				return;
			}
			// enqueue the final partial.upak part immediately
			uploadLock.acquire();
			packingDone = true;
			uploadLock.release();
			enqueuePartUpload(partPaths[partPaths.length - 1], partPaths.length - 1, curBytes);

			sys.thread.Thread.create(function()
			{
				// wait for all pipelined part uploads to finish using a progress-aware inactivity deadline
				// (resets to +120s whenever any bytes or parts advance, preventing false timeouts on large mods)
				var lastProgressAt = Sys.time();
				var lastSeenParts = -1;
				var lastSeenBytes = -1.0;
				var idleDeadlineSec:Float = Math.max(30.0, OnlineCloudDrop.dynamicTimeoutSec);
				while ((Sys.time() - lastProgressAt) < idleDeadlineSec)
				{
					uploadLock.acquire();
					var doneAll = (partsUploaded >= partPaths.length) || uploadFailed || !connected || room == null || isCloudDropCancelled(tid);
					var curParts = partsUploaded;
					var curBytesDone = 0.0;
					for (b in partDoneBytes) curBytesDone += b;
					uploadLock.release();
					if (curParts != lastSeenParts || curBytesDone > lastSeenBytes + 32768.0)
					{
						lastSeenParts = curParts;
						lastSeenBytes = curBytesDone;
						lastProgressAt = Sys.time();
					}
					if (doneAll) break;
					Sys.sleep(0.08);
				}
				uploadLock.acquire();
				var hadErr = uploadFailed || (partsUploaded < partPaths.length);
				var emittedCount = nextUrlToSend;
				var cachedUrlsSnap = savedPartUrls.copy();
				var errMsg = uploadErrDetail.length > 0 ? uploadErrDetail : 'upload timeout (${partsUploaded}/${partPaths.length})';
				var finalTotal = totalPackedBytes;
				var finalParts = partPaths.length;
				uploadLock.release();

				cleanupParts();
				if (!silent) OnlineModSync.clearProgressIf(doneTid);

				if (isCloudDropCancelled(doneTid))
				{
					var cancelWaiters = popCoalesceWaiters();
					runOnMain(function()
					{
						_hostDropMeta.remove(doneTid);
						if (silent) _silentHostTids.remove(doneTid);
						for (w in cancelWaiters)
						{
							if (isCloudDropCancelled(w.tid)) continue;
							var wm = _hostDropMeta.get(w.tid);
							_hostDropCachedKeyByTid.remove(w.tid);
							if (connected && room != null && wm != null)
								startHostCloudDropFallback(w.tid, wm.modF, wm.manifest, wm.files, wm.streamOpt, wm.streamExt, wm.silent, wm.excluded, wm.retries, onlyKey, null, false, true);
							else if (connected)
								sendJson({t: 'modCancel', transferId: w.tid, reason: 'drop_upload_failed'});
						}
					});
					return;
				}
				if (hadErr)
				{
					var errWaiters = popCoalesceWaiters();
					if (onEdgeOnlyFail != null && emittedCount == 0)
					{
						if (!silent) OnlineModSync.addTransferLog('[NetPolicy] Edge ($onlyKey) fallo ($errMsg) -> fallback a P2P directo', true);
						runOnMain(function()
						{
							_hostDropMeta.remove(doneTid);
							if (connected && room != null)
								onEdgeOnlyFail();
							else if (silent)
								_silentHostTids.remove(doneTid);
							for (w in errWaiters)
							{
								_hostDropMeta.remove(w.tid);
								_hostDropCachedKeyByTid.remove(w.tid);
								if (w.silent) _silentHostTids.remove(w.tid);
								if (connected && !isCloudDropCancelled(w.tid))
									sendJson({t: 'modCancel', transferId: w.tid, reason: 'drop_upload_failed'});
							}
						});
						return;
					}
					if (!silent) OnlineModSync.addTransferLog('Cloud Drop subida fallo: $errMsg', true);
					runOnMain(function()
					{
						_hostDropMeta.remove(doneTid);
						if (silent) _silentHostTids.remove(doneTid);
						if (!silent)
						{
							recordNetMetric('cloud_failed', {
								role: 'host',
								mod: modF,
								song: room != null ? room.song : '',
								reason: errMsg
							});
						}
						if (connected) sendJson({t: 'modCancel', transferId: doneTid, reason: 'drop_upload_failed'});
						for (w in errWaiters)
						{
							_hostDropMeta.remove(w.tid);
							_hostDropCachedKeyByTid.remove(w.tid);
							if (w.silent) _silentHostTids.remove(w.tid);
							if (connected && !isCloudDropCancelled(w.tid))
								sendJson({t: 'modCancel', transferId: w.tid, reason: 'drop_upload_failed'});
						}
						if (!silent)
						{
							pushLocalSystemChat('[Net] Cloud Drop fallo: $errMsg');
							if (onRoomUpdated != null) onRoomUpdated();
						}
					});
				}
				else
				{
					var totSec = Math.max(0.05, Sys.time() - dropStartT);
					var totBps = finalTotal / totSec;
					var summary = '[Net] Cloud Drop subido ($finalParts partes, ${OnlineModSync.formatBytes(finalTotal)} en ${Math.round(totSec * 10) / 10}s @ ${OnlineModSync.formatBytes(totBps)}/s)';
					if (!silent) OnlineModSync.addTransferLog(summary);
					if (OnlineCloudDrop.dynamicDropCacheReuse && OnlineCloudDrop.dynamicDropCacheTtlSec > 0 && dropBucketKey.length > 0 && emittedCount == finalParts && finalParts > 0 && cachedUrlsSnap.length == finalParts)
					{
						uploadLock.acquire();
						storeHostDropUrlCache(dropBucketKey, doneTid, cachedUrlsSnap, finalParts, packInfo.bytes, packInfo.map, packInfo.count);
						uploadLock.release();
					}
					runOnMain(function()
					{
						_usedCloudDropThisSession = true;
						if (silent) _silentHostTids.remove(doneTid);
						if (!silent)
						{
							recordNetMetric('cloud_ok', {
								role: 'host',
								mod: modF,
								song: room != null ? room.song : '',
								mb: finalTotal / 1048576.0,
								sec: totSec,
								kbps: totBps / 1024.0
							});
						}
						if (connected) sendJson({t: 'modComplete', transferId: doneTid});
						var doneWaiters = popCoalesceWaiters();
						for (w in doneWaiters)
						{
							if (w.silent) _silentHostTids.remove(w.tid);
							if (connected && !isCloudDropCancelled(w.tid))
								sendJson({t: 'modComplete', transferId: w.tid});
						}
						if (!silent)
						{
							pushLocalSystemChat(summary);
							if (onRoomUpdated != null) onRoomUpdated();
						}
					});
				}
			});
		}, streamExt, true, false, silent, false, false, OnlineCloudDrop.dynamicCompress);
		if (!silent) OnlineModSync.setTransferTransport(tid, 'DROP');
		OnlineModSync.onHostAck(tid, 999999999);
	}

	static function startHostProgressiveRelay(
		tid:String,
		modF:String,
		manifestSnap:Array<OnlineModSync.ModManifestEntry>,
		filesSnap:Array<Int>,
		streamOpt:Bool,
		streamExt:Bool,
		silent:Bool,
		excludeHosts:Array<String>,
		retryNum:Int,
		onlyKey:String,
		onEdgeOnlyFail:Void->Void
	)
	{
		var expectedBytes = 0;
		for (fi in filesSnap)
		{
			if (fi >= 0 && fi < manifestSnap.length && manifestSnap[fi] != null && manifestSnap[fi].s > 0)
				expectedBytes += manifestSnap[fi].s;
		}
		var startT = Sys.time();
		var openErr = {err: ''};
		sys.thread.Thread.create(function()
		{
			var opened = OnlineCloudDrop.openProgressiveStream(expectedBytes, openErr);
			if (opened == null || opened.id.length == 0)
			{
				var reason = openErr.err.length > 0 ? openErr.err : 'stream open failed';
				if (!silent) OnlineModSync.addTransferLog('[Server] Open fallo ($reason)', true);
				runOnMain(function()
				{
					if (!connected || room == null)
					{
						if (silent) _silentHostTids.remove(tid);
						return;
					}
					if (OnlineCloudDrop.dynamicFallbackToStore)
					{
						if (!silent) OnlineModSync.addTransferLog('[Server] Fallback a envio por partes (store)...');
						startHostCloudDropFallback(tid, modF, manifestSnap, filesSnap, streamOpt, streamExt, silent, excludeHosts, retryNum, onlyKey, onEdgeOnlyFail, true);
					}
					else if (onEdgeOnlyFail != null)
					{
						onEdgeOnlyFail();
					}
					else
					{
						sendJson({t: 'modCancel', transferId: tid, reason: 'drop_upload_failed'});
					}
				});
				return;
			}
			var writer:OnlineCloudDrop.ProgressiveStreamWriter = null;
			try
			{
				writer = new OnlineCloudDrop.ProgressiveStreamWriter(
					opened.putUrl,
					opened.writeKey,
					OnlineCloudDrop.dynamicStreamChunkBytes,
					OnlineCloudDrop.dynamicTimeoutSec,
					OnlineCloudDrop.dynamicDropToken
				);
			}
			catch (e:Dynamic)
			{
				var wErr = Std.string(e);
				if (!silent) OnlineModSync.addTransferLog('[Server] Connect fallo ($wErr)', true);
				runOnMain(function()
				{
					if (!connected || room == null)
					{
						if (silent) _silentHostTids.remove(tid);
						return;
					}
					if (OnlineCloudDrop.dynamicFallbackToStore)
						startHostCloudDropFallback(tid, modF, manifestSnap, filesSnap, streamOpt, streamExt, silent, excludeHosts, retryNum, onlyKey, onEdgeOnlyFail, true);
					else if (onEdgeOnlyFail != null)
						onEdgeOnlyFail();
					else
						sendJson({t: 'modCancel', transferId: tid, reason: 'drop_upload_failed'});
				});
				return;
			}
			var emitted = false;
			var lastUi = 0.0;
			var progSec = Math.max(0.05, OnlineCloudDrop.dynamicProgressMs / 1000.0);
			var maxPct = 0;
			runOnMain(function()
			{
				if (!connected || room == null)
				{
					writer.abort();
					if (silent) _silentHostTids.remove(tid);
					return;
				}
				emitted = true;
				sendJson({
					t: 'p2pDropUrl',
					transferId: tid,
					url: opened.url,
					partIdx: 0,
					totalParts: 1,
					stream: true,
					expectedBytes: expectedBytes
				});
				if (!silent)
				{
					OnlineModSync.addTransferLog('[Server] Stream abierto -> ${opened.url} (${OnlineModSync.formatBytes(expectedBytes)})');
					OnlineModSync.setTransferTransport(tid, 'LIVE');
				}
				OnlineModSync.startHostUpload(tid, modF, manifestSnap, filesSnap, streamOpt, function(pkt:Bytes)
				{
					if (pkt == null) return true;
					if (!connected || room == null) { writer.abort(); return false; }
					OnlineModSync.onHostAck(tid, 999999999);
					var ok = writer.writeFrame(pkt);
					if (ok && !silent)
					{
						var nowT = Sys.time();
						if (nowT - lastUi >= progSec)
						{
							lastUi = nowT;
							var sent = writer.bytesSent;
							var tot = expectedBytes > 0 ? expectedBytes : Math.max(1, sent);
							var rawP = Std.int(Math.min(99, Math.round((sent / tot) * 100)));
							if (rawP > maxPct) maxPct = rawP;
							var bps = sent / Math.max(0.05, nowT - startT);
							OnlineModSync.setExternalUploadProgress(tid, modF, sent, expectedBytes, bps, 'Server', maxPct, 'LIVE');
						}
					}
					return ok;
				}, function(doneTid:String, success:Bool)
				{
					var finOk = success && writer.finish();
					if (!finOk) writer.abort();
					var sentBytes = writer.bytesSent;
					var totSec = Math.max(0.05, Sys.time() - startT);
					var totBps = sentBytes / totSec;
					if (!silent) OnlineModSync.clearProgressIf(doneTid);
					runOnMain(function()
					{
						if (silent) _silentHostTids.remove(doneTid);
						if (!finOk)
						{
							var eMsg = writer.lastError.length > 0 ? writer.lastError : 'stream write failed';
							if (!silent) OnlineModSync.addTransferLog('[Server] Stream fallo: $eMsg', true);
							if (!emitted && onEdgeOnlyFail != null && connected && room != null)
								onEdgeOnlyFail();
							else if (connected)
								sendJson({t: 'modCancel', transferId: doneTid, reason: 'drop_upload_failed'});
							if (!silent) pushLocalSystemChat('[Net] Server fallo: $eMsg');
						}
						else
						{
							_usedCloudDropThisSession = true;
							var summary = '[Net] Server OK (${OnlineModSync.formatBytes(sentBytes)} en ${Math.round(totSec * 10) / 10}s @ ${OnlineModSync.formatBytes(totBps)}/s)';
							if (!silent) OnlineModSync.addTransferLog(summary);
							if (connected) sendJson({t: 'modComplete', transferId: doneTid});
							if (!silent) pushLocalSystemChat(summary);
						}
						if (!silent && onRoomUpdated != null) onRoomUpdated();
					});
				}, streamExt, true, true, silent, false, false, OnlineCloudDrop.dynamicCompress);
				OnlineModSync.onHostAck(tid, 999999999);
			});
		});
	}
	#end

	static function handleBinaryMessage(data:Bytes)
	{
		if (data != null && data.length >= 8 && data.get(0) == OnlineVoiceChat.VOICE_BINARY_OPCODE)
		{
			OnlineVoiceChat.onIncomingVoicePacket(data);
			return;
		}
		#if sys
		OnlineModSync.handleGuestBinaryChunk(data,
			function(tid:String, seq:Int, bytes:Int, pct:Int)
			{
				sendJson({t: 'modAck', transferId: tid, seq: seq, receivedBytes: bytes, percent: pct});
			},
			function(doneTid:String)
			{
				OnlineModSync.addTransferLog('Guest descarga completa ($doneTid): ${OnlineModSync.formatBytes(_lastRequestedBytes)}');
				_lastCancelledPrompt = null;
				_guestRetryAttempts = 0;
				_p2pRetryCount = 0;
				pendingModPrompt = null;
				sendJson({t: 'modComplete', transferId: doneTid});
				if (!isPassiveSpectator())
					sendJson({t: 'modStatus', state: 'ready', percent: 100});
				if (onRoomUpdated != null) onRoomUpdated();
				if (!inMatch && onSongPreviewReady != null) onSongPreviewReady();
				tryLaunchPendingPassiveMatch();
			}
		);
		#end
	}

	static function getSuggestionApiBaseUrl():String
	{
		return getConnectedHttpBaseUrl();
	}

	static function enqueueSuggestionDynamic(raw:Dynamic)
	{
		if (raw == null) return;
		var id:String = raw.id != null ? Std.string(raw.id).trim() : '';
		var title:String = raw.title != null ? Std.string(raw.title).trim() : '';
		var question:String = raw.question != null ? Std.string(raw.question).trim() : title;
		if (id.length == 0 || title.length == 0) return;
		if (backend.ClientPrefs.isSuggestionAnswered(id)) return;
		if (_dismissedSessionSuggestions.exists(id)) return;
		for (existing in pendingSuggestions)
			if (existing != null && existing.id == id) return;
		pendingSuggestions.push({
			id: id,
			title: title,
			question: question,
			createdAt: raw.createdAt != null ? Std.parseFloat(Std.string(raw.createdAt)) : 0.0
		});
	}

	public static function removePendingSuggestion(id:String)
	{
		if (id == null || id.length == 0) return;
		var i = pendingSuggestions.length - 1;
		while (i >= 0)
		{
			if (pendingSuggestions[i] == null || pendingSuggestions[i].id == id)
				pendingSuggestions.splice(i, 1);
			i--;
		}
	}

	public static function dismissSuggestionForSession(id:String)
	{
		if (id == null || id.length == 0) return;
		_dismissedSessionSuggestions.set(id, true);
		removePendingSuggestion(id);
	}

	public static function dismissSuggestionForever(id:String)
	{
		if (id == null || id.length == 0) return;
		backend.ClientPrefs.markSuggestionAnswered(id);
		_dismissedSessionSuggestions.set(id, true);
		removePendingSuggestion(id);
	}

	public static function drainBackgroundSuggestions()
	{
		#if sys
		_suggMutex.acquire();
		var items:Array<OnlineSuggestionItem> = null;
		if (_suggReadyQueue.length > 0)
		{
			items = _suggReadyQueue.copy();
			_suggReadyQueue = [];
		}
		_suggMutex.release();
		if (items != null)
		{
			for (it in items) enqueueSuggestionDynamic(it);
		}
		#end
	}

	public static function fetchActiveSuggestionsAsync()
	{
		if (_suggestionFetchStarted) return;
		_suggestionFetchStarted = true;
		#if sys
		var devId:String = backend.ClientPrefs.getOrCreateDeviceId();
		var url = getSuggestionApiBaseUrl() + '/api/suggestions/active?deviceId=' + StringTools.urlEncode(devId);
		sys.thread.Thread.create(function()
		{
			try
			{
				var req = new haxe.Http(url);
				req.cnxTimeout = 6;
				var rawResp:String = null;
				req.onData = function(d:String) { rawResp = d; };
				req.onError = function(_:String) {};
				req.request(false);
				if (rawResp == null || rawResp.length <= 2)
				{
					_suggestionFetchStarted = false;
					return;
				}
				var parsed:Dynamic = haxe.Json.parse(rawResp);
				if (parsed != null && parsed.ok == true && parsed.suggestions != null && Std.isOfType(parsed.suggestions, Array))
				{
					var arr:Array<Dynamic> = cast parsed.suggestions;
					var out:Array<OnlineSuggestionItem> = [];
					for (it in arr)
					{
						if (it == null || it.id == null || it.title == null) continue;
						out.push({
							id: Std.string(it.id).trim(),
							title: Std.string(it.title).trim(),
							question: it.question != null ? Std.string(it.question).trim() : Std.string(it.title).trim(),
							createdAt: it.createdAt != null ? Std.parseFloat(Std.string(it.createdAt)) : 0.0
						});
					}
					if (out.length > 0)
					{
						_suggMutex.acquire();
						for (o in out) _suggReadyQueue.push(o);
						_suggMutex.release();
					}
				}
			}
			catch (_:Dynamic)
			{
				_suggestionFetchStarted = false;
			}
		});
		#end
	}

	public static function clearSuggestionReplyCallback()
	{
		_suggestionReplyCb = null;
	}

	public static function sendSuggestionReplyHttpFallback(suggestionId:String, text:String)
	{
		var sgId:String = suggestionId != null ? suggestionId.trim() : '';
		var cleanText:String = text != null ? text.trim() : '';
		if (sgId.length == 0 || cleanText.length == 0) return;
		var devId:String = backend.ClientPrefs.getOrCreateDeviceId();
		var plat:String = #if android 'Android' #elseif windows 'PC' #elseif linux 'Linux' #elseif mac 'macOS' #else 'Desktop' #end;
		var author:String = (account != null && account.username != null && account.username.length > 0)
			? ('@' + account.username)
			: getNickname();
		#if sys
		var url = getSuggestionApiBaseUrl() + '/api/suggestions/reply';
		var payload = haxe.Json.stringify({
			suggestionId: sgId,
			deviceId: devId,
			author: author,
			platform: plat,
			text: cleanText
		});
		sys.thread.Thread.create(function()
		{
			try
			{
				var req = new haxe.Http(url);
				req.cnxTimeout = 8;
				req.setHeader('Content-Type', 'application/json');
				req.setPostData(payload);
				req.onData = function(_:String) {};
				req.onError = function(_:String) {};
				req.request(true);
			}
			catch (_:Dynamic) {}
		});
		#end
	}

	public static function submitSuggestionReply(suggestionId:String, text:String, ?onDone:Bool->String->Void)
	{
		var sgId:String = suggestionId != null ? suggestionId.trim() : '';
		var cleanText:String = text != null ? text.trim() : '';
		if (sgId.length == 0 || cleanText.length == 0)
		{
			if (onDone != null) onDone(false, 'Empty response.');
			return;
		}
		var devId:String = backend.ClientPrefs.getOrCreateDeviceId();
		var plat:String = #if android 'Android' #elseif windows 'PC' #elseif linux 'Linux' #elseif mac 'macOS' #else 'Desktop' #end;

		var sentWs = false;
		if (connected)
		{
			_suggestionReplyCb = onDone;
			sentWs = sendJson({
				t: 'suggestionReply',
				suggestionId: sgId,
				deviceId: devId,
				platform: plat,
				text: cleanText
			});
			if (!sentWs) _suggestionReplyCb = null;
		}

		backend.ClientPrefs.markSuggestionAnswered(sgId);
		removePendingSuggestion(sgId);
		if (sentWs) return;

		// offline / WS send failed: send via HTTPS POST in background thread and close immediately
		sendSuggestionReplyHttpFallback(sgId, cleanText);
		if (onDone != null) onDone(true, '');
	}

	public static function tryOpenPendingSuggestion(state:flixel.FlxState):Bool
	{
		drainBackgroundSuggestions();
		if (state == null || state.subState != null || inMatch) return false;
		if (pendingSuggestions.length == 0) return false;

		var next:OnlineSuggestionItem = null;
		while (pendingSuggestions.length > 0)
		{
			var cand = pendingSuggestions[0];
			if (cand == null || backend.ClientPrefs.isSuggestionAnswered(cand.id) || _dismissedSessionSuggestions.exists(cand.id))
			{
				pendingSuggestions.shift();
				continue;
			}
			next = cand;
			break;
		}
		if (next == null) return false;

		state.openSubState(new online.substates.OnlineSuggestionSubState(next));
		return true;
	}

	// peer-to-Peer custom skin sync (works for both guests and host)
	public static var peerSkinVersion:Int = 0;

	static var _publishedPeerSkinSig:String = '';
	static var _publishedPeerSkinEpoch:Int = 0;
	static var _localPeerSkinKey:String = '';
	static var _localPeerSkinFiles:Array<{rel:String, abs:String, s:Int, c:String}> = [];
	static var _activePeerSkinRecvs:Map<String, {
		ownerId:String,
		skinKey:String,
		skin:String,
		filesBuf:Map<String, haxe.io.BytesBuffer>,
		filesExpectedSize:Map<String, Int>,
		done:Bool
	}> = new Map();
	static var _requestedPeerSkinKeys:Map<String, Float> = new Map();
	static var _requestedSkinKeyInFlight:Map<String, Float> = new Map();

	static function isSkinKeyDownloadInFlight(skinKeyLow:String):Bool
	{
		if (skinKeyLow == null || skinKeyLow.length == 0) return false;
		for (rec in _activePeerSkinRecvs)
		{
			if (rec != null && !rec.done && rec.skinKey != null && rec.skinKey.toLowerCase() == skinKeyLow)
				return true;
		}
		var ts = _requestedSkinKeyInFlight.get(skinKeyLow);
		return (ts != null && (haxe.Timer.stamp() - ts) < 15.0);
	}
	static var _knownPeerSkinManifests:Map<String, Dynamic> = new Map();
	static var _peerSkinUrls:Map<String, String> = new Map();
	static var _failedSkinUrls:Map<String, Bool> = new Map();
	static var _peerSkinRenderMissing:Map<String, String> = new Map();
	static var _warnedUnpublishedSkin:String = '';

	public static function setPeerSkinRenderMissing(playerId:String, skinId:String, isMissing:Bool)
	{
		if (playerId == null || playerId.length == 0 || playerId == myId) return;
		var skLow = (skinId != null) ? skinId.trim().toLowerCase() : '';
		var changed = false;
		if (isMissing && skLow.length > 0)
		{
			if (_peerSkinRenderMissing.get(playerId) != skLow)
			{
				_peerSkinRenderMissing.set(playerId, skLow);
				changed = true;
			}
		}
		else if (_peerSkinRenderMissing.exists(playerId))
		{
			_peerSkinRenderMissing.remove(playerId);
			changed = true;
		}
		if (changed) sendClientPresenceFlags(false);
	}

	static function clearPeerSkinState()
	{
		_publishedPeerSkinSig = '';
		_publishedPeerSkinEpoch++;
		_localPeerSkinKey = '';
		_localPeerSkinFiles = [];
		#if sys
		for (tid in _activePeerSkinRecvs.keys())
			OnlineP2PTransfer.cancelSession(tid);
		#end
		_activePeerSkinRecvs.clear();
		_deferredPeerSkinP2PTids.clear();
		_skinFallbackToP2P.clear();
		_requestedPeerSkinKeys.clear();
		_requestedSkinKeyInFlight.clear();
		_knownPeerSkinManifests.clear();
		_peerSkinUrls.clear();
		_failedSkinUrls.clear();
		_peerSkinRenderMissing.clear();
		_warnedUnpublishedSkin = '';
		_attemptedMirrorKeys.clear();
		_dismissedFullModKeys.clear();
		_p2pMirrorFallbackKey = '';
		currentMatchMirrorUrl = '';
		clearFullModPrompt();
		_lastPresenceFlagsSig = '';
		_lastSpeakSentLvl = 0.0;
	}

	static var _lastPresenceFlagsSig:String = '';
	static var _lastSpeakSentAt:Float = 0.0;
	static var _lastSpeakSentLvl:Float = 0.0;

	public static function sendClientPresenceFlags(force:Bool = false)
	{
		if (!connected || room == null) return;
		var vEn = OnlineVoiceChat.hasConsent() && !OnlineVoiceChat.muteAllActive;
		var mutedIds:Array<String> = OnlineVoiceChat.getMutedPeerIdsForRoom();
		mutedIds.sort(Reflect.compare);
		var showSkins:Bool = backend.ClientPrefs.data.onlineCustomSkins;
		var hidSkins:Array<String> = [];
		var pendSkins:Array<String> = [];
		if (room.members != null)
		{
			for (m in room.members)
			{
				if (m == null || m.id == null || m.id == myId) continue;
				if (isPlayerSkinHidden(m.id))
					hidSkins.push(m.id);
				var mSk:String = (m.skin != null) ? m.skin.trim().toLowerCase() : '';
				if (mSk.length > 0)
				{
					var addedPend = false;
					for (rec in _activePeerSkinRecvs)
					{
						if (rec != null && !rec.done && rec.skin != null && rec.skin.trim().toLowerCase() == mSk)
						{
							pendSkins.push(m.id);
							addedPend = true;
							break;
						}
					}
					if (!addedPend && _peerSkinRenderMissing.get(m.id) == mSk)
						pendSkins.push(m.id);
				}
			}
		}
		hidSkins.sort(Reflect.compare);
		pendSkins.sort(Reflect.compare);
		var sig = room.id + '|' + (vEn ? '1' : '0') + '|' + (showSkins ? '1' : '0') + '|' + mutedIds.join(',') + '|' + hidSkins.join(',') + '|' + pendSkins.join(',');
		if (!force && sig == _lastPresenceFlagsSig) return;
		_lastPresenceFlagsSig = sig;
		sendJson({
			t: 'voiceState',
			voiceEnabled: vEn,
			mutedPeerIds: mutedIds,
			showCustomSkins: showSkins,
			hiddenSkinIds: hidSkins,
			pendingSkinIds: pendSkins
		});
	}

	public static function sendVoiceSpeakLevel(level:Float)
	{
		if (!connected || room == null) return;
		var clamped:Float = (level > 0.04) ? Math.min(1.0, level) : 0.0;
		var now:Float = haxe.Timer.stamp();
		if (clamped == 0.0 && _lastSpeakSentLvl == 0.0) return;
		if (clamped > 0.0 && (now - _lastSpeakSentAt) < 0.09) return;
		if (clamped == 0.0 && (now - _lastSpeakSentAt) < 0.06 && _lastSpeakSentLvl > 0.0) return;
		_lastSpeakSentAt = now;
		_lastSpeakSentLvl = clamped;
		sendJson({t: 'voiceSpeak', level: Math.round(clamped * 100) / 100.0});
	}

	public static function isPeerDeafenedToMe(p:OnlinePlayer):{deaf:Bool, mutedMe:Bool}
	{
		if (p == null || p.id == myId) return {deaf: false, mutedMe: false};
		var mutedMe = false;
		if (p.mutedPeerIds != null && myId != null && myId.length > 0)
		{
			for (mid in p.mutedPeerIds)
				if (mid == myId) { mutedMe = true; break; }
		}
		var deaf = (p.voiceDeafened == true) || mutedMe;
		return {deaf: deaf, mutedMe: mutedMe};
	}

	static var _cachedMySkinVanillaKey:String = '__UNINIT__';
	static var _cachedMySkinIsVanilla:Bool = false;

	public static function getPeerSkinVisibilityState(p:OnlinePlayer):{canSee:Bool, downloading:Bool}
	{
		if (p == null || p.id == myId) return {canSee: true, downloading: false};
		var mySk = getSkin().trim();
		if (mySk.length == 0) return {canSee: true, downloading: false};
		#if sys
		var activeMod:String = (room != null && room.isBaseSong != true && room.modFolder != null) ? room.modFolder : '';
		var vKey = mySk.toLowerCase() + '|' + activeMod.toLowerCase();
		if (vKey != _cachedMySkinVanillaKey)
		{
			_cachedMySkinVanillaKey = vKey;
			var mySrc = OnlineCharPreviewUtil.findSkinSourceAnywhere(mySk, activeMod);
			_cachedMySkinIsVanilla = (mySrc != null && mySrc.kind == 'vanilla' && OnlineCharPreviewUtil.isBaseVanillaCharacter(mySk));
		}
		if (_cachedMySkinIsVanilla)
			return {canSee: true, downloading: false};
		#end
		if (p.showCustomSkins == false) return {canSee: false, downloading: false};
		if (p.hiddenSkinIds != null && myId != null && myId.length > 0)
		{
			for (hid in p.hiddenSkinIds)
				if (hid == myId) return {canSee: false, downloading: false};
		}
		if (p.pendingSkinIds != null && myId != null && myId.length > 0)
		{
			for (pid in p.pendingSkinIds)
				if (pid == myId) return {canSee: false, downloading: true};
		}
		return {canSee: true, downloading: false};
	}

	public static function canPeerSeeMySkin(p:OnlinePlayer):Bool
	{
		return getPeerSkinVisibilityState(p).canSee;
	}

	#if sys
	static function publishOwnPeerSkinIfNeeded(force:Bool = false)
	{
		if (!connected || room == null || !room.allowSkins || inMatch) return;
		var sk = getSkin().trim();
		var optSig:String = (room.streamOptimized == true) ? (isStreamOptExtreme() ? 'ext' : 'lite') : 'raw';
		var sig = room.id + '||' + sk.toLowerCase() + '||' + optSig;
		if (!force && sig == _publishedPeerSkinSig) return;
		_publishedPeerSkinSig = sig;
		var myEpoch:Int = ++_publishedPeerSkinEpoch;

		var activeMod:String = (room.isBaseSong == true || room.modFolder == null) ? '' : room.modFolder;
		var skSrc = (sk.length > 0) ? OnlineCharPreviewUtil.findSkinSourceAnywhere(sk, activeMod) : null;
		if (sk.length == 0 || skSrc == null || skSrc.kind == 'vanilla')
		{
			_localPeerSkinKey = '';
			_localPeerSkinFiles = [];
			sendJson({t: 'peerSkinManifest', skin: '', skinKey: '', files: []});
			return;
		}

		var sKey:String = OnlineCharPreviewUtil.sanitizeSkinKey(sk);
		if (sKey.length == 0) return;

		var skinModUrl:String = '';
		if (skSrc.modFolder != null && skSrc.modFolder.length > 0)
			skinModUrl = online.mods.GameBananaClient.getLocalModUrl(skSrc.modFolder);
		#if sys
		if (skinModUrl.length == 0)
		{
			var cachedUrlFile = mobile.StorageUtil.getModsCacheDirectory() + '_peer_skins/_online_skins/' + sKey + '/mod_url.txt';
			if (sys.FileSystem.exists(cachedUrlFile))
				skinModUrl = online.mods.GameBananaClient.sanitizeMirrorUrl(try sys.io.File.getContent(cachedUrlFile) catch (_:Dynamic) '');
		}
		#end

		sys.thread.Thread.create(function()
		{
			var _pubT0:Float = haxe.Timer.stamp();
			try
			{
				var rawList = OnlineCharPreviewUtil.collectSkinTransferFiles(sk, activeMod);
				if (rawList == null || rawList.length == 0)
				{
					backend.DebugTrace.code('ONL:SKIN_PUB_SKIP', 'skin=' + sk + ' reason=no_files');
					runOnMain(function()
					{
						if (myEpoch != _publishedPeerSkinEpoch || !connected || room == null) return;
						if (_warnedUnpublishedSkin != sk.toLowerCase())
						{
							_warnedUnpublishedSkin = sk.toLowerCase();
							pushLocalSystemChat('Skin "$sk" could not be shared with other players (missing sprite/data files).');
						}
					});
					return;
				}
				var entries:Array<{rel:String, abs:String, s:Int, c:String}> = [];
				var wireFiles:Array<Dynamic> = [];
				var totalBytes = 0;
				var skippedTooBig = 0;
				for (sf in rawList)
				{
					if (sf == null || sf.abs == null || !sys.FileSystem.exists(sf.abs) || sys.FileSystem.isDirectory(sf.abs)) continue;
					try
					{
						var st = sys.FileSystem.stat(sf.abs);
						if (st.size <= 0) continue;
						if (totalBytes + st.size > 25 * 1024 * 1024) { skippedTooBig++; continue; }
						var b = sys.io.File.getBytes(sf.abs);
						var crc = StringTools.hex(haxe.crypto.Crc32.make(b), 8).toLowerCase();
						entries.push({rel: sf.rel, abs: sf.abs, s: st.size, c: crc});
						wireFiles.push({p: sf.rel, s: st.size, c: crc});
						totalBytes += st.size;
					}
					catch (_:Dynamic) {}
				}
				if (entries.length == 0 || skippedTooBig > 0)
				{
					backend.DebugTrace.code('ONL:SKIN_PUB_SKIP', 'skin=' + sk + ' entries=' + entries.length + ' skippedTooBig=' + skippedTooBig);
					if (entries.length == 0)
					{
						runOnMain(function()
						{
							if (myEpoch != _publishedPeerSkinEpoch || !connected || room == null) return;
							if (_warnedUnpublishedSkin != sk.toLowerCase())
							{
								_warnedUnpublishedSkin = sk.toLowerCase();
								pushLocalSystemChat('Skin "$sk" exceeds the 25 MB share limit — other players cannot download it.');
							}
						});
						return;
					}
					else
					{
						var skippedN:Int = skippedTooBig;
						runOnMain(function()
						{
							if (myEpoch != _publishedPeerSkinEpoch || !connected || room == null) return;
							if (_warnedUnpublishedSkin != sk.toLowerCase())
							{
								_warnedUnpublishedSkin = sk.toLowerCase();
								pushLocalSystemChat('Skin "$sk": skipped $skippedN file(s) over the 25 MB share limit — other players may see a fallback character.');
							}
						});
					}
				}
				var _pubMs:Int = Math.round((haxe.Timer.stamp() - _pubT0) * 1000);
				runOnMain(function()
				{
					if (myEpoch != _publishedPeerSkinEpoch || !connected || room == null || !room.allowSkins) return;
					_localPeerSkinKey = sKey;
					_localPeerSkinFiles = entries;
					backend.DebugTrace.code('ONL:SKIN_PUB', 'skin=' + sk + ' kind=' + skSrc.kind + ' files=' + entries.length + ' bytes=' + totalBytes + ' dt=' + _pubMs + 'ms');
					sendJson({
						t: 'peerSkinManifest',
						skin: sk,
						skinKey: sKey,
						files: wireFiles,
						modUrl: skinModUrl
					});
				});
			}
			catch (_:Dynamic) {}
		});
	}

	static function clearRequestedPeerSkinKeysForOwner(ownerId:String)
	{
		if (ownerId == null || ownerId.length == 0) return;
		var prefix = ownerId + ':';
		var toDrop:Array<String> = [];
		for (k in _requestedPeerSkinKeys.keys())
			if (k != null && k.startsWith(prefix)) toDrop.push(k);
		for (k in toDrop)
			_requestedPeerSkinKeys.remove(k);
	}

	static function handlePeerSkinAvailable(msg:Dynamic)
	{
		if (room == null || !room.allowSkins) return;
		var ownerId:String = msg.ownerId != null ? Std.string(msg.ownerId).trim() : '';
		var skin:String = msg.skin != null ? Std.string(msg.skin).trim() : '';
		var skinKey:String = msg.skinKey != null ? Std.string(msg.skinKey).trim() : '';
		if (ownerId.length == 0 || ownerId == myId || skin.length == 0 || skinKey.length == 0) return;

		var rawFiles:Array<Dynamic> = Std.isOfType(msg.files, Array) ? cast msg.files : [];
		if (rawFiles.length == 0) return;

		// Remember latest manifest even when player is hidden so unhiding can re-fetch immediately.
		_knownPeerSkinManifests.set(ownerId, msg);

		// respect "Show custom skins" OFF and per-player hidden skin toggle (zero downloads)
		if (!shouldDisplayPlayerSkin(ownerId)) return;

		var reqKey = ownerId + ':' + skinKey;
		var modUrl:String = msg.modUrl != null ? online.mods.GameBananaClient.sanitizeMirrorUrl(Std.string(msg.modUrl)) : '';
		if (modUrl.length > 0)
		{
			_peerSkinUrls.set(reqKey, modUrl);
			_peerSkinUrls.set(skinKey, modUrl);
		}
		var skinKeyLow:String = skinKey.toLowerCase();
		var nowT:Float = haxe.Timer.stamp();
		var prevReq = _requestedPeerSkinKeys.get(reqKey);
		if (prevReq != null && (nowT - prevReq) < 12.0) return;
		if (isSkinKeyDownloadInFlight(skinKeyLow)) return;
		_requestedPeerSkinKeys.set(reqKey, nowT);

		var filesSnap:Array<{p:String, s:Int, c:String}> = [];
		for (rf in rawFiles)
		{
			if (rf == null || rf.p == null) continue;
			filesSnap.push({
				p: Std.string(rf.p).replace('\\', '/').trim(),
				s: rf.s != null ? Std.int(rf.s) : 0,
				c: rf.c != null ? Std.string(rf.c).trim().toLowerCase() : ''
			});
		}
		if (filesSnap.length == 0) return;

		var activeMod:String = (room.isBaseSong == true || room.modFolder == null) ? '' : room.modFolder;
		sys.thread.Thread.create(function()
		{
			try
			{
				var peerBase = mobile.StorageUtil.getModsCacheDirectory() + '_peer_skins/';
				var allCached = true;
				for (f in filesSnap)
				{
					var target = peerBase + f.p;
					if (!sys.FileSystem.exists(target) || sys.FileSystem.isDirectory(target)) { allCached = false; break; }
					try
					{
						var st = sys.FileSystem.stat(target);
						if (f.s > 0 && st.size != f.s) { allCached = false; break; }
						if (f.c.length > 0)
						{
							var crc = StringTools.hex(haxe.crypto.Crc32.make(sys.io.File.getBytes(target)), 8).toLowerCase();
							if (crc != f.c) { allCached = false; break; }
						}
					}
					catch (_:Dynamic) { allCached = false; break; }
				}
				if (allCached)
				{
					runOnMain(function()
					{
						OnlineCharPreviewUtil.invalidateSkinSourceCache();
						peerSkinVersion++;
						if (onRoomUpdated != null) onRoomUpdated();
					});
					return;
				}

				var localHit = OnlineCharPreviewUtil.findSkinSourceAnywhere(skin, activeMod);
				if (localHit != null) return;

				// Missing locally: transfer the tiny skin bundle directly via P2P (with automatic Cloud Drop fallback)
				// instead of downloading an entire multi-hundred-MB GameBanana/Drive full-mod archive.
				// Prioritize active song mod transfers over background skin sync so both don't contend for bandwidth.
				runOnMain(function()
				{
					function dispatchSkinReq(retriesLeft:Int)
					{
						if (!connected || room == null || inMatch || !shouldDisplayPlayerSkin(ownerId)) return;
						var me = getLocalPlayer();
						var songSyncBusy:Bool = isSelectingSong || _diffInFlight
							|| (me != null && (me.modState == 'downloading' || me.modState == 'checking'));
						if (songSyncBusy && retriesLeft > 0)
						{
							backend.DebugTrace.code('ONL:SKIN_DEFER', 'owner=' + ownerId + ' skin=' + skin + ' left=' + retriesLeft);
							new flixel.util.FlxTimer().start(2.0, function(_) dispatchSkinReq(retriesLeft - 1));
							return;
						}
						if (isSkinKeyDownloadInFlight(skinKeyLow)) return;
						_requestedSkinKeyInFlight.set(skinKeyLow, haxe.Timer.stamp());
						backend.DebugTrace.code('ONL:SKIN_REQ', 'owner=' + ownerId + ' skin=' + skin + ' key=' + skinKey + ' files=' + filesSnap.length);
						sendJson({
							t: 'requestPeerSkin',
							ownerId: ownerId,
							skinKey: skinKey
						});
					}
					dispatchSkinReq(4);
				});
			}
			catch (_:Dynamic) {}
		});
	}

	static function buildPeerSkinFrames(files:Array<{rel:String, abs:String, s:Int, c:String}>):Array<Bytes>
	{
		var frames:Array<Bytes> = [];
		var CHUNK_SZ = 32768;
		for (f in files)
		{
			if (f == null || f.abs == null || !sys.FileSystem.exists(f.abs)) continue;
			try
			{
				var raw:Bytes = sys.io.File.getBytes(f.abs);
				var relBytes:Bytes = Bytes.ofString(f.rel);
				var totalLen:Int = raw.length;
				var off = 0;
				while (off < totalLen || totalLen == 0)
				{
					var take = Std.int(Math.min(CHUNK_SZ, totalLen - off));
					var pkt = Bytes.alloc(1 + 2 + relBytes.length + 4 + 4 + take);
					var p = 0;
					pkt.set(p++, 1);
					pkt.set(p++, (relBytes.length >> 8) & 0xFF);
					pkt.set(p++, relBytes.length & 0xFF);
					pkt.blit(p, relBytes, 0, relBytes.length);
					p += relBytes.length;
					pkt.set(p++, (totalLen >> 24) & 0xFF);
					pkt.set(p++, (totalLen >> 16) & 0xFF);
					pkt.set(p++, (totalLen >> 8) & 0xFF);
					pkt.set(p++, totalLen & 0xFF);
					pkt.set(p++, (off >> 24) & 0xFF);
					pkt.set(p++, (off >> 16) & 0xFF);
					pkt.set(p++, (off >> 8) & 0xFF);
					pkt.set(p++, off & 0xFF);
					if (take > 0) pkt.blit(p, raw, off, take);
					frames.push(pkt);
					off += take;
					if (totalLen == 0) break;
				}
			}
			catch (_:Dynamic) {}
		}
		var eof = Bytes.alloc(1);
		eof.set(0, 2);
		frames.push(eof);
		return frames;
	}

	static function uploadPeerSkinViaDrop(tid:String, filesCopy:Array<{rel:String, abs:String, s:Int, c:String}>, ?onlyKey:String = null, ?onFailed:Void->Void = null)
	{
		sys.thread.Thread.create(function()
		{
			var tmpPath = mobile.StorageUtil.getModsCacheDirectory() + '_peer_skin_tmp_' + tid + '.bin';
			var url:String = null;
			try
			{
				var frames = buildPeerSkinFrames(filesCopy);
				var out = sys.io.File.write(tmpPath, true);
				for (fr in frames)
				{
					var hdr = Bytes.alloc(4);
					hdr.set(0, (fr.length >> 24) & 0xFF);
					hdr.set(1, (fr.length >> 16) & 0xFF);
					hdr.set(2, (fr.length >> 8) & 0xFF);
					hdr.set(3, fr.length & 0xFF);
					out.writeFullBytes(hdr, 0, 4);
					out.writeFullBytes(fr, 0, fr.length);
				}
				out.close();
				url = OnlineCloudDrop.uploadBundleFile(tmpPath, null, null, null, onlyKey);
				try { if (sys.FileSystem.exists(tmpPath)) sys.FileSystem.deleteFile(tmpPath); } catch (_:Dynamic) {}
			}
			catch (_:Dynamic)
			{
				try { if (sys.FileSystem.exists(tmpPath)) sys.FileSystem.deleteFile(tmpPath); } catch (_:Dynamic) {}
			}
			if (url != null && url.length > 0)
			{
				runOnMain(function()
				{
					if (connected) sendJson({t: 'p2pDropUrl', transferId: tid, url: url, partIdx: 0, totalParts: 1});
				});
			}
			else if (onFailed != null)
			{
				runOnMain(function()
				{
					_skinFallbackToP2P.remove(tid);
					if (connected) onFailed();
				});
			}
			else
			{
				runOnMain(function()
				{
					_skinFallbackToP2P.remove(tid);
				});
			}
		});
	}

	static function handlePeerSkinSend(msg:Dynamic)
	{
		var tid:String = msg.transferId != null ? Std.string(msg.transferId).trim() : '';
		var skinKey:String = msg.skinKey != null ? Std.string(msg.skinKey).trim() : '';
		if (tid.length == 0 || skinKey.length == 0 || skinKey != _localPeerSkinKey || _localPeerSkinFiles.length == 0) return;

		var filesCopy = _localPeerSkinFiles.copy();
		var runSkinP2P = function()
		{
			var localIps:Array<String> = [];
			try
			{
				for (iface in LanDiscovery.getLocalInterfaces())
					if (iface != null && iface.ip != null && iface.ip.length > 0) localIps.push(iface.ip);
			}
			catch (_:Dynamic) {}

			OnlineP2PTransfer.startSession(tid, true, localIps,
				function(eps)
				{
					runOnMain(function()
					{
						if (connected) sendJson({t: 'p2pOffer', transferId: tid, endpoints: eps});
					});
				},
				function(ok, sess)
				{
					if (ok && sess != null)
					{
						sys.thread.Thread.create(function()
						{
							try
							{
								var frames = buildPeerSkinFrames(filesCopy);
								for (fr in frames)
								{
									if (sess.closed) break;
									sess.sendFrame(fr);
								}
								Sys.sleep(0.45);
							}
							catch (_:Dynamic) {}
							runOnMain(function()
							{
								if (connected) sendJson({t: 'modComplete', transferId: tid});
							});
						});
					}
					else
					{
						// P2P failed -> fall back to cloud drop upload (same allowed drop hosts)
						uploadPeerSkinViaDrop(tid, filesCopy, null, null);
					}
				},
				null,
				true
			);
		};

		if (serverTransferPolicy == 'edge_only')
		{
			OnlineModSync.addTransferLog('[NetPolicy] Skin solo por edge -> ${OnlineCloudDrop.dynamicRelayUrl}');
			uploadPeerSkinViaDrop(tid, filesCopy, 'server_edge', null);
		}
		else if (serverTransferPolicy == 'edge_first' && OnlineCloudDrop.dynamicRelayUrl.length > 0 && !OnlineCloudDrop.isHostCooledDown('server_edge'))
		{
			OnlineModSync.addTransferLog('[NetPolicy] Skin edge primero -> ${OnlineCloudDrop.dynamicRelayUrl} (fallback P2P)');
			var p2pStarted = false;
			var triggerSkinP2P = function()
			{
				if (p2pStarted) return;
				p2pStarted = true;
				_skinFallbackToP2P.remove(tid);
				runSkinP2P();
			};
			var nowFb = Sys.time();
			var staleFb:Array<String> = [];
			for (k => v in _skinFallbackToP2P)
				if (v == null || (nowFb - v.at) > 120.0) staleFb.push(k);
			for (k in staleFb) _skinFallbackToP2P.remove(k);
			_skinFallbackToP2P.set(tid, {fn: triggerSkinP2P, at: nowFb});
			uploadPeerSkinViaDrop(tid, filesCopy, 'server_edge', triggerSkinP2P);
		}
		else
		{
			runSkinP2P();
		}
	}

	static function ensureParentDirForFile(absPath:String)
	{
		var norm = absPath.replace('\\', '/');
		var slash = norm.lastIndexOf('/');
		if (slash <= 0) return;
		var dir = norm.substr(0, slash);
		if (sys.FileSystem.exists(dir)) return;
		var parts = dir.split('/');
		var acc = norm.startsWith('/') ? '/' : '';
		for (pt in parts)
		{
			if (pt.length == 0) continue;
			acc = (acc.length == 0 || acc == '/') ? (acc + pt) : (acc + '/' + pt);
			if (acc.endsWith(':')) continue;
			try { if (!sys.FileSystem.exists(acc)) sys.FileSystem.createDirectory(acc); } catch (_:Dynamic) {}
		}
	}

	static function feedPeerSkinFrame(tid:String, frame:Bytes)
	{
		var rec = _activePeerSkinRecvs.get(tid);
		if (rec == null || rec.done || frame == null || frame.length < 1) return;
		var kind:Int = frame.get(0);
		if (kind == 1 && frame.length >= 11)
		{
			var relLen:Int = (frame.get(1) << 8) | frame.get(2);
			if (relLen <= 0 || 3 + relLen + 8 > frame.length) return;
			var rel = frame.getString(3, relLen).replace('\\', '/').trim();
			var reqPref = ('_online_skins/' + rec.skinKey + '/').toLowerCase();
			if (!rel.toLowerCase().startsWith(reqPref) || rel.indexOf('..') >= 0) return;
			var p:Int = 3 + relLen;
			var totalSize:Int = (frame.get(p) << 24) | (frame.get(p + 1) << 16) | (frame.get(p + 2) << 8) | frame.get(p + 3);
			p += 4;
			var off:Int = (frame.get(p) << 24) | (frame.get(p + 1) << 16) | (frame.get(p + 2) << 8) | frame.get(p + 3);
			p += 4;
			var chunkLen:Int = frame.length - p;
			var bb = rec.filesBuf.get(rel);
			if (bb == null)
			{
				bb = new haxe.io.BytesBuffer();
				rec.filesBuf.set(rel, bb);
				rec.filesExpectedSize.set(rel, totalSize);
			}
			if (chunkLen > 0) bb.addBytes(frame, p, chunkLen);
		}
		else if (kind == 2)
		{
			rec.done = true;
			var peerBase = mobile.StorageUtil.getModsCacheDirectory() + '_peer_skins/';
			for (rel in rec.filesBuf.keys())
			{
				try
				{
					var data = rec.filesBuf.get(rel).getBytes();
					var dest = peerBase + rel;
					ensureParentDirForFile(dest);
					var tmpDest = dest + '.ptmp';
					sys.io.File.saveBytes(tmpDest, data);
					if (sys.FileSystem.exists(dest)) try { sys.FileSystem.deleteFile(dest); } catch (_:Dynamic) {}
					sys.FileSystem.rename(tmpDest, dest);
				}
				catch (_:Dynamic) {}
			}
			// Preserve source GameBanana/Drive link alongside P2P-cached skin so future peers know its origin
			var savedUrl = _peerSkinUrls.get(rec.skinKey);
			if (savedUrl != null && savedUrl.length > 0)
			{
				try
				{
					var urlFile = peerBase + '_online_skins/' + rec.skinKey + '/mod_url.txt';
					ensureParentDirForFile(urlFile);
					sys.io.File.saveContent(urlFile, savedUrl);
				}
				catch (_:Dynamic) {}
			}
			runOnMain(function()
			{
				_activePeerSkinRecvs.remove(tid);
				_deferredPeerSkinP2PTids.remove(tid);
				if (rec.skinKey != null && rec.skinKey.length > 0)
					_requestedSkinKeyInFlight.remove(rec.skinKey.toLowerCase());
				OnlineP2PTransfer.cancelSession(tid);
				OnlineCharPreviewUtil.invalidateSkinSourceCache();
				if (rec.ownerId != null && rec.ownerId.length > 0)
					_peerSkinRenderMissing.remove(rec.ownerId);
				backend.DebugTrace.code('ONL:SKIN_RX_DONE', 'tid=' + tid + ' owner=' + rec.ownerId + ' skin=' + rec.skin + ' files=' + Lambda.count(rec.filesBuf));
				if (connected) sendJson({t: 'modComplete', transferId: tid});
				sendClientPresenceFlags(true);
				peerSkinVersion++;
				if (onRoomUpdated != null) onRoomUpdated();
			});
		}
	}

	static function startPeerSkinP2PRecv(tid:String, ?initialEps:Array<OnlineP2PTransfer.P2PEndpoint>)
	{
		var localIps:Array<String> = [];
		try
		{
			for (iface in LanDiscovery.getLocalInterfaces())
				if (iface != null && iface.ip != null && iface.ip.length > 0) localIps.push(iface.ip);
		}
		catch (_:Dynamic) {}

		OnlineP2PTransfer.startSession(tid, false, localIps,
			function(eps)
			{
				runOnMain(function()
				{
					if (connected) sendJson({t: 'p2pOffer', transferId: tid, endpoints: eps});
				});
			},
			function(ok, _sess)
			{
				if (!ok)
				{
					runOnMain(function()
					{
						if (connected && _activePeerSkinRecvs.exists(tid))
							sendJson({t: 'p2pFallback', transferId: tid});
					});
				}
			},
			function(frame:Bytes)
			{
				feedPeerSkinFrame(tid, frame);
			},
			true
		);
		if (initialEps != null && initialEps.length > 0)
			OnlineP2PTransfer.onPeerEndpoints(tid, initialEps);
	}

	static function handlePeerSkinRecv(msg:Dynamic)
	{
		var tid:String = msg.transferId != null ? Std.string(msg.transferId).trim() : '';
		var hostId:String = msg.hostId != null ? Std.string(msg.hostId).trim() : '';
		var skinKey:String = msg.skinKey != null ? Std.string(msg.skinKey).trim() : '';
		var skin:String = msg.skin != null ? Std.string(msg.skin).trim() : '';
		if (tid.length == 0 || skinKey.length == 0) return;

		_activePeerSkinRecvs.set(tid, {
			ownerId: hostId,
			skinKey: skinKey,
			skin: skin,
			filesBuf: new Map(),
			filesExpectedSize: new Map(),
			done: false
		});
		sendClientPresenceFlags(true);
		backend.DebugTrace.code('ONL:SKIN_RX_START', 'tid=' + tid + ' owner=' + hostId + ' skin=' + skin);

		if (serverTransferPolicy == 'edge_only')
		{
			OnlineModSync.addTransferLog('[NetPolicy] Esperando skin por edge ($tid)...');
			return;
		}
		if (serverTransferPolicy == 'edge_first' && OnlineCloudDrop.dynamicRelayUrl.length > 0)
		{
			_deferredPeerSkinP2PTids.set(tid, true);
			OnlineModSync.addTransferLog('[NetPolicy] Esperando skin por edge primero ($tid; P2P listo si falla)...');
			return;
		}
		startPeerSkinP2PRecv(tid);
	}

	static function downloadPeerSkinDropUrl(tid:String, url:String)
	{
		sys.thread.Thread.create(function()
		{
			var ok = false;
			try
			{
				ok = OnlineCloudDrop.downloadAndFeed(url, function(frame:Bytes)
				{
					feedPeerSkinFrame(tid, frame);
				}, function() return !_activePeerSkinRecvs.exists(tid));
			}
			catch (_:Dynamic)
			{
				ok = false;
			}
			if (!ok)
			{
				runOnMain(function()
				{
					var rec = _activePeerSkinRecvs.get(tid);
					if (rec != null && !rec.done)
					{
						OnlineCloudDrop.markProviderBlocked(url);
						if (serverTransferPolicy == 'edge_only')
						{
							_activePeerSkinRecvs.remove(tid);
							_deferredPeerSkinP2PTids.remove(tid);
							if (rec.skinKey != null && rec.skinKey.length > 0)
								_requestedSkinKeyInFlight.remove(rec.skinKey.toLowerCase());
							sendClientPresenceFlags(true);
						}
						else
						{
							// Reset partial buffers and ask sender to fall back to direct P2P.
							rec.filesBuf.clear();
							rec.filesExpectedSize.clear();
							_deferredPeerSkinP2PTids.set(tid, true);
							if (connected) sendJson({t: 'p2pFallback', transferId: tid});
						}
					}
				});
			}
		});
	}
	#end
}
