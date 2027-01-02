package online;

import haxe.Json;
import haxe.crypto.Base64;
import haxe.crypto.Sha1;
import haxe.io.Bytes;
import haxe.io.BytesBuffer;
import haxe.io.Eof;
import haxe.io.Error;
#if sys
import sys.net.Address;
import sys.net.Host;
import sys.net.Socket;
import sys.net.UdpSocket;
import sys.thread.Mutex;
import sys.thread.Thread;
#end

using StringTools;

#if sys
private typedef LanClient =
{
	var id:String;
	var sock:Socket;
	var upgraded:Bool;
	var rxBuf:Bytes;
	var rxHead:Int;
	var rxLen:Int;
	var fragOpcode:Int;
	var fragBuf:BytesBuffer;
	var txQueue:Array<Bytes>;
	var txOffset:Int;
	var txQueuedBytes:Int;
	var name:String;
	var platform:String;
	var version:String;
	var skin:String;
	var allowCharSwap:Bool;
	var voiceEnabled:Bool;
	var roomId:String;
	var lastActivityAt:Float;
	var lastPingSentAt:Float;
	var closed:Bool;
}

private typedef LanMember =
{
	var id:String;
	var name:String;
	var platform:String;
	var isHost:Bool;
	var isSpectator:Bool;
	var bfSide:Bool;
	var slotIndex:Int;
	var skin:String;
	var allowCharSwap:Bool;
	var pickingSkin:Bool;
	var ping:Int;
	var modState:String;
	var modPercent:Int;
	var modMissingFiles:Int;
	var modMissingBytes:Int;
	var ready:Bool;
	var lobbyReady:Bool;
	var ended:Bool;
	var leftMatch:Bool;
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

private typedef LanManifestItem =
{
	var p:String;
	var s:Int;
	var c:String;
}

private typedef LanRoom =
{
	var id:String;
	var name:String;
	var version:String;
	var hostId:String;
	var songSelectorId:String;
	var songProviderId:String;
	var isPrivate:Bool;
	var password:String;
	var maxPlayers:Int;
	var noFail:Bool;
	var allowSkins:Bool;
	var disableModcharts:Bool;
	var notesOnly:Bool;
	var turnCountdown:Bool;
	var fairPlayLock:Bool;
	var disableShaders:Bool;
	var shadersPolicy:String;
	var sideMode:String;
	var hasModchart:Bool;
	var modchartInfo:String;
	var hostDisableNoteRGB:Bool;
	var hostDisableNoteRGBPixel:Bool;
	var hostColorlessNotes:Bool;
	var hostDisableSplashRGB:Bool;
	var hostNoteColorScope:String;
	var winCondition:String;
	var syncMode:String;
	var transferMode:String;
	var streamOptimized:Bool;
	var streamOptExtreme:Bool;
	var inGame:Bool;
	var matchStarted:Bool;
	var song:String;
	var songPath:String;
	var diff:String;
	var diffList:Array<String>;
	var modFolder:String;
	var modTitle:String;
	var weekName:String;
	var isBaseSong:Bool;
	var isCodename:Bool;
	var isVSlice:Bool;
	var voiceTrack:String;
	var portKeys:Int;
	var overchart:Int;
	var mirrorUrl:String;
	var chartHash:String;
	var manifest:Array<LanManifestItem>;
	var manifestTotalBytes:Int;
	var memberOrder:Array<String>;
	var members:Map<String, LanMember>;
	var bannedKeys:Map<String, Bool>;
	var chat:Array<Dynamic>;
	var readyDeadlineAt:Float;
	var endDeadlineAt:Float;
	var lobbyStageIdx:Int;
}

private typedef LanTransfer =
{
	var transferId:String;
	var roomId:String;
	var hostId:String;
	var guestId:String;
	var indices:Array<Int>;
	var totalBytes:Int;
	var remainingBytes:Int;
	var createdAt:Float;
}
#end

class LanLocalServer
{
	static inline final WS_GUID:String = '258EAFA5-E914-47DA-95CA-C5AB0DC85B11';
	static inline final MAX_CHAT_HISTORY:Int = 45;
	static inline final MAX_ROOM_PLAYERS:Int = 8;
	static inline final READY_TIMEOUT_SEC:Float = 75.0;
	static inline final END_GRACE_SEC:Float = 6.0;
	static inline final MAX_MANIFEST_FILES:Int = 8000;
	static inline final MAX_SINGLE_FILE_BYTES:Int = 256 * 1024 * 1024;
	static inline final MAX_MANIFEST_TOTAL_BYTES:Int = 1024 * 1024 * 1024;
	static inline final MAX_BINARY_CHUNK_BYTES:Int = 524288;
	static inline final MAX_CLIENT_TX_QUEUE_BYTES:Int = 12 * 1024 * 1024;

	public static var isRunning(default, null):Bool = false;
	public static var boundPort(default, null):Int = LanDiscovery.DEFAULT_LAN_PORT;
	public static var lastError(default, null):String = '';

	#if sys
	static var _stateMutex:Mutex = new Mutex();
	static var _startLock:sys.thread.Lock = new sys.thread.Lock();
	static var _stopLock:sys.thread.Lock = new sys.thread.Lock();
	static var _stopRequested:Bool = false;
	static var _startDone:Bool = false;
	static var _startOk:Bool = false;
	static var _nextIdCounter:Int = 1;

	static var _clients:Map<String, LanClient> = new Map();
	static var _rooms:Map<String, LanRoom> = new Map();
	static var _transfers:Map<String, LanTransfer> = new Map();
	static var _forceImmediateBeacon:Bool = false;
	#end

	public static function start(preferredPort:Int = LanDiscovery.DEFAULT_LAN_PORT):Bool
	{
		#if sys
		if (isRunning) return true;

		_stateMutex.acquire();
		_stopRequested = false;
		_startDone = false;
		_startOk = false;
		lastError = '';
		_stateMutex.release();
		while (_startLock.wait(0.0)) {}

		Thread.create(function()
		{
			try
			{
				runServerThread(preferredPort);
			}
			catch (e:Dynamic)
			{
				trace('[LanLocalServer] Server thread error: $e');
				_stateMutex.acquire();
				lastError = 'LAN Server error: ' + Std.string(e);
				_startOk = false;
				_startDone = true;
				isRunning = false;
				_stateMutex.release();
				_startLock.release();
				_stopLock.release();
			}
		});

		var deadline = Sys.time() + 2.0;
		while (true)
		{
			_stateMutex.acquire();
			var done = _startDone;
			var ok = _startOk;
			_stateMutex.release();
			if (done) return ok;
			var rem:Float = deadline - Sys.time();
			if (rem <= 0.0) break;
			_startLock.wait(Math.min(0.25, rem));
		}

		lastError = 'Timed out starting local LAN server.';
		stop();
		return false;
		#else
		lastError = 'LAN hosting requires a native target.';
		return false;
		#end
	}

	public static function stop()
	{
		#if sys
		if (!isRunning)
		{
			_stateMutex.acquire();
			_stopRequested = true;
			_stateMutex.release();
			return;
		}
		while (_stopLock.wait(0.0)) {}
		_stateMutex.acquire();
		_stopRequested = true;
		_stateMutex.release();

		// wait briefly on lock (server thread exits within ~8ms) without freezing main thread for 1s
		var deadline = Sys.time() + 0.20;
		while (isRunning)
		{
			var rem:Float = deadline - Sys.time();
			if (rem <= 0.0) break;
			_stopLock.wait(rem);
		}
		#end
	}

	#if sys
	static inline function nowEpochMs():Float
	{
		return Date.now().getTime();
	}

	static function makeId(len:Int = 8):String
	{
		var hex = '0123456789abcdef';
		var sb = new StringBuf();
		_nextIdCounter = (_nextIdCounter + 1) & 0xFFFF;
		var seed:Int = _nextIdCounter ^ Std.random(0x7FFFFFFF);
		for (i in 0...len)
		{
			var v = (Std.random(16) ^ ((seed >> ((i & 3) * 4)) & 0xF)) & 0xF;
			sb.addChar(hex.charCodeAt(v));
		}
		return sb.toString();
	}

	static function makeRoomCode():String
	{
		var alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
		for (_ in 0...64)
		{
			var sb = new StringBuf();
			for (_ in 0...6)
				sb.addChar(alphabet.charCodeAt(Std.random(alphabet.length)));
			var code = sb.toString();
			if (!_rooms.exists(code)) return code;
		}
		return makeId(6).toUpperCase();
	}

	static function sanitizeText(v:Dynamic, maxLen:Int = 64):String
	{
		if (v == null) return '';
		var s = Std.string(v);
		var sb = new StringBuf();
		for (i in 0...s.length)
		{
			var c = s.charCodeAt(i);
			if (c < 32) sb.addChar(32);
			else sb.addChar(c);
		}
		var out = sb.toString().trim();
		return out.length > maxLen ? out.substr(0, maxLen) : out;
	}

	static function encodeServerFrame(opcode:Int, payload:Bytes):Bytes
	{
		var len:Int = payload != null ? payload.length : 0;
		var hdrLen:Int = 2 + (len < 126 ? 0 : (len < 65536 ? 2 : 8));
		var frame = Bytes.alloc(hdrLen + len);
		var p = 0;
		frame.set(p++, 0x80 | (opcode & 0x0F));
		if (len < 126)
		{
			frame.set(p++, len);
		}
		else if (len < 65536)
		{
			frame.set(p++, 126);
			frame.set(p++, (len >> 8) & 0xFF);
			frame.set(p++, len & 0xFF);
		}
		else
		{
			frame.set(p++, 127);
			frame.set(p++, 0);
			frame.set(p++, 0);
			frame.set(p++, 0);
			frame.set(p++, 0);
			frame.set(p++, (len >>> 24) & 0xFF);
			frame.set(p++, (len >>> 16) & 0xFF);
			frame.set(p++, (len >>> 8) & 0xFF);
			frame.set(p++, len & 0xFF);
		}
		if (len > 0) frame.blit(p, payload, 0, len);
		return frame;
	}

	static function queueRaw(c:LanClient, data:Bytes)
	{
		if (c == null || c.closed || data == null || data.length == 0) return;
		if (c.txQueuedBytes + data.length > MAX_CLIENT_TX_QUEUE_BYTES * 2)
		{
			// stalled client cannot drain TX buffer; close to prevent unbounded RAM growth
			c.closed = true;
			return;
		}
		c.txQueue.push(data);
		c.txQueuedBytes += data.length;
	}

	static function sendFrame(c:LanClient, opcode:Int, payload:Bytes)
	{
		if (c == null || c.closed || !c.upgraded) return;
		queueRaw(c, encodeServerFrame(opcode, payload));
	}

	static function sendJson(c:LanClient, obj:Dynamic)
	{
		if (c == null || c.closed || !c.upgraded) return;
		var txt = Json.stringify(obj);
		sendFrame(c, 0x01, Bytes.ofString(txt));
	}

	static function broadcastRoom(room:LanRoom, obj:Dynamic, ?excludeId:String = null)
	{
		if (room == null) return;
		var frame = encodeServerFrame(0x01, Bytes.ofString(Json.stringify(obj)));
		for (cid in room.memberOrder)
		{
			if (excludeId != null && cid == excludeId) continue;
			var c = _clients.get(cid);
			if (c != null && !c.closed && c.upgraded)
				queueRaw(c, frame);
		}
	}

	static function countClients():Int
	{
		var n = 0;
		for (c in _clients) if (c.upgraded && !c.closed) n++;
		return n;
	}

	static function countRooms():Int
	{
		var n = 0;
		for (_ in _rooms) n++;
		return n;
	}

	static function reassignSlots(room:LanRoom)
	{
		var bfIdx = 0;
		var dadIdx = 0;
		for (cid in room.memberOrder)
		{
			var m = room.members.get(cid);
			if (m == null) continue;
			if (m.isSpectator) m.slotIndex = -1;
			else if (m.bfSide) m.slotIndex = bfIdx++;
			else m.slotIndex = dadIdx++;
		}
	}

	static function getActivePlayers(room:LanRoom):Array<LanMember>
	{
		var list:Array<LanMember> = [];
		for (cid in room.memberOrder)
		{
			var m = room.members.get(cid);
			if (m != null && !m.isSpectator) list.push(m);
		}
		return list;
	}

	static function serializeMember(m:LanMember):Dynamic
	{
		return {
			id: m.id,
			name: m.name,
			platform: m.platform,
			isHost: m.isHost,
			isSpectator: m.isSpectator,
			bfSide: m.bfSide,
			slotIndex: m.slotIndex,
			skin: m.skin,
			allowCharSwap: m.allowCharSwap,
			pickingSkin: m.pickingSkin,
			ping: m.ping,
			modState: m.modState,
			modPercent: m.modPercent,
			modMissingFiles: m.modMissingFiles,
			modMissingBytes: m.modMissingBytes,
			ready: m.ready,
			lobbyReady: m.lobbyReady,
			score: m.score,
			misses: m.misses,
			accuracy: m.accuracy
		};
	}

	static function serializeRoomState(room:LanRoom):Dynamic
	{
		reassignSlots(room);
		var membersArr:Array<Dynamic> = [];
		for (cid in room.memberOrder)
		{
			var m = room.members.get(cid);
			if (m != null) membersArr.push(serializeMember(m));
		}
		return {
			t: 'roomState',
			room: {
				id: room.id,
				name: room.name,
				hostId: room.hostId,
				songSelectorId: room.songSelectorId.length > 0 ? room.songSelectorId : room.hostId,
				songProviderId: room.songProviderId.length > 0 ? room.songProviderId : room.hostId,
				isPrivate: room.isPrivate,
				hasPassword: room.password.length > 0,
				maxPlayers: room.maxPlayers,
				noFail: room.noFail,
				allowSkins: room.allowSkins,
				disableModcharts: room.disableModcharts,
				notesOnly: room.notesOnly,
				turnCountdown: room.turnCountdown,
				fairPlayLock: room.fairPlayLock,
				disableShaders: room.shadersPolicy == 'off',
				shadersPolicy: room.shadersPolicy,
				sideMode: (room.sideMode == 'bf' || room.sideMode == 'dad') ? room.sideMode : 'auto',
				hasModchart: room.hasModchart,
				modchartInfo: room.modchartInfo,
				hostDisableNoteRGB: room.hostDisableNoteRGB,
				hostDisableNoteRGBPixel: room.hostDisableNoteRGBPixel,
				hostColorlessNotes: room.hostColorlessNotes,
				hostDisableSplashRGB: room.hostDisableSplashRGB,
				hostNoteColorScope: room.hostNoteColorScope,
				winCondition: room.winCondition,
				syncMode: room.syncMode,
				transferMode: room.transferMode != null ? room.transferMode : 'link',
				streamOptimized: room.streamOptimized,
				streamOptExtreme: room.streamOptExtreme,
				inGame: room.inGame,
				song: room.song,
				songPath: room.songPath,
				diff: room.diff,
				diffList: room.diffList,
				modFolder: room.modFolder,
				modTitle: room.modTitle,
				weekName: room.weekName,
				isBaseSong: room.isBaseSong,
				isCodename: room.isCodename,
				isVSlice: room.isVSlice,
				voiceTrack: room.voiceTrack,
				portKeys: room.portKeys,
				overchart: room.overchart,
				manifestCount: room.manifest.length,
				manifestTotalBytes: room.manifestTotalBytes,
				lobbyStageIdx: room.lobbyStageIdx,
				members: membersArr
			}
		};
	}

	static function serializePublicRooms():Array<Dynamic>
	{
		var out:Array<Dynamic> = [];
		for (room in _rooms)
		{
			var host = room.members.get(room.hostId);
			var activeCount:Int = getActivePlayers(room).length;
			out.push({
				id: room.id,
				name: room.name,
				hostName: host != null ? host.name : 'Host',
				song: room.song.length > 0 ? room.song : 'No song selected',
				modFolder: room.modFolder,
				playerCount: activeCount,
				totalCount: room.memberOrder.length,
				maxPlayers: room.maxPlayers,
				inGame: room.inGame,
				hasPassword: room.password.length > 0,
				streamOptimized: room.streamOptimized,
				syncMode: room.syncMode,
				winCondition: room.winCondition
			});
		}
		return out;
	}

	static function pushSystemChat(room:LanRoom, text:String)
	{
		var msg:Dynamic = {
			t: 'chat',
			from: '',
			name: 'System',
			text: sanitizeText(text, 1600),
			system: true,
			ts: nowEpochMs()
		};
		room.chat.push(msg);
		if (room.chat.length > MAX_CHAT_HISTORY) room.chat.shift();
		broadcastRoom(room, msg);
	}

	static function sendManifestToClient(room:LanRoom, c:LanClient)
	{
		if (room == null || c == null || room.song.length == 0) return;
		sendJson(c, {
			t: 'songManifest',
			song: room.song,
			songPath: room.songPath,
			diff: room.diff,
			diffList: room.diffList,
			modFolder: room.modFolder,
			modTitle: room.modTitle,
			weekName: room.weekName,
			isBaseSong: room.isBaseSong,
			isCodename: room.isCodename,
			isVSlice: room.isVSlice,
			voiceTrack: room.voiceTrack,
			portKeys: room.portKeys,
			overchart: room.overchart,
			mirrorUrl: room.mirrorUrl != null ? room.mirrorUrl : '',
			chartHash: room.chartHash != null ? room.chartHash : '',
			syncMode: room.syncMode,
			streamOptimized: room.streamOptimized,
			streamOptExtreme: room.streamOptExtreme,
			totalBytes: room.manifestTotalBytes,
			files: room.manifest
		});
	}

	static function cancelTransfersForRoom(roomId:String, reason:String)
	{
		var toDel:Array<String> = [];
		for (tid => tr in _transfers)
		{
			if (tr.roomId == roomId)
			{
				var h = _clients.get(tr.hostId);
				var g = _clients.get(tr.guestId);
				if (h != null) sendJson(h, {t: 'modCancel', transferId: tid, reason: reason});
				if (g != null) sendJson(g, {t: 'modCancel', transferId: tid, reason: reason});
				toDel.push(tid);
			}
		}
		for (tid in toDel) _transfers.remove(tid);
	}

	static function cancelTransfersForClient(clientId:String, reason:String)
	{
		var toDel:Array<String> = [];
		for (tid => tr in _transfers)
		{
			if (tr.hostId == clientId || tr.guestId == clientId)
			{
				var otherId = tr.hostId == clientId ? tr.guestId : tr.hostId;
				var other = _clients.get(otherId);
				if (other != null) sendJson(other, {t: 'modCancel', transferId: tid, reason: reason});
				toDel.push(tid);
			}
		}
		for (tid in toDel) _transfers.remove(tid);
	}

	static function tryAutoStartMatch(room:LanRoom)
	{
		if (room == null || room.inGame || room.song == null || room.song.length == 0) return;
		var active = getActivePlayers(room);
		if (active.length == 0) return;
		for (m in active)
		{
			if (!m.lobbyReady || m.modState != 'ready' || m.pickingSkin) return;
		}
		if (room.sideMode == 'bf' || room.sideMode == 'dad')
		{
			var forcedBf = (room.sideMode == 'bf');
			for (m in active) m.bfSide = forcedBf;
		}
		else if (active.length == 2 && active[0].bfSide == active[1].bfSide)
		{
			active[1].bfSide = !active[0].bfSide;
		}
		reassignSlots(room);
		launchMatch(room, active);
	}

	static function launchMatch(room:LanRoom, active:Array<LanMember>)
	{
		room.inGame = true;
		room.matchStarted = false;
		room.readyDeadlineAt = Sys.time() + READY_TIMEOUT_SEC;
		room.endDeadlineAt = 0.0;
		for (cid in room.memberOrder)
		{
			var m = room.members.get(cid);
			if (m == null) continue;
			m.ready = false;
			m.ended = false;
			m.leftMatch = false;
			m.score = 0;
			m.misses = 0;
			m.accuracy = 100.0;
			m.sicks = 0;
			m.goods = 0;
			m.bads = 0;
			m.shits = 0;
			m.maxCombo = 0;
			m.ratingFC = '';
		}

		var playersArr:Array<Dynamic> = [for (m in active) serializeMember(m)];
		broadcastRoom(room, {
			t: 'enterPlayState',
			song: room.song,
			songPath: room.songPath,
			diff: room.diff,
			diffList: room.diffList,
			modFolder: room.modFolder,
			modTitle: room.modTitle,
			weekName: room.weekName,
			isBaseSong: room.isBaseSong,
			isCodename: room.isCodename,
			isVSlice: room.isVSlice,
			voiceTrack: room.voiceTrack,
			portKeys: room.portKeys,
			overchart: room.overchart,
			syncMode: room.syncMode,
			transferMode: room.transferMode != null ? room.transferMode : 'link',
			streamOptimized: room.streamOptimized,
			streamOptExtreme: room.streamOptExtreme,
			noFail: room.noFail,
			allowSkins: room.allowSkins,
			disableModcharts: room.disableModcharts,
			notesOnly: room.notesOnly,
			turnCountdown: room.turnCountdown,
			fairPlayLock: room.fairPlayLock,
			disableShaders: room.shadersPolicy == 'off',
			shadersPolicy: room.shadersPolicy,
			hostDisableNoteRGB: room.hostDisableNoteRGB,
			hostDisableNoteRGBPixel: room.hostDisableNoteRGBPixel,
			hostColorlessNotes: room.hostColorlessNotes,
			hostDisableSplashRGB: room.hostDisableSplashRGB,
			hostNoteColorScope: room.hostNoteColorScope,
			winCondition: room.winCondition,
			songProviderId: room.songProviderId.length > 0 ? room.songProviderId : room.hostId,
			players: playersArr
		});
		broadcastRoom(room, serializeRoomState(room));
	}

	static function checkAllPlayersReady(room:LanRoom)
	{
		if (!room.inGame || room.matchStarted) return;
		var active = getActivePlayers(room);
		if (active.length == 0) return;
		for (m in active) if (!m.ready && !m.leftMatch) return;

		room.matchStarted = true;
		room.readyDeadlineAt = 0.0;

		var maxHalfRtt = 0.0;
		for (m in active)
		{
			if (m.leftMatch) continue;
			var half = Math.min(350.0, Math.max(0.0, m.ping * 0.5));
			if (half > maxHalfRtt) maxHalfRtt = half;
		}
		var nowTs:Float = nowEpochMs();
		// generous LAN lead time (700..1200 ms) gives simultaneous countdown starts across PC & mid-range phones
		var leadMs = Std.int(Math.max(700, Math.min(1200, Math.round(maxHalfRtt + 500))));
		var startAtServerMs:Float = nowTs + leadMs;

		for (cid in room.memberOrder)
		{
			var m = room.members.get(cid);
			var c = _clients.get(cid);
			if (m == null || m.leftMatch || c == null || c.closed || !c.upgraded) continue;
			var myHalf = Math.min(350.0, Math.max(0.0, m.ping * 0.5));
			var startDelayMs = Std.int(Math.max(50, Math.round(leadMs - myHalf)));
			sendJson(c, {
				t: 'startSong',
				ts: nowTs,
				serverTs: nowTs,
				startAtServerMs: startAtServerMs,
				startDelayMs: startDelayMs
			});
		}
	}

	static function finalizeMatch(room:LanRoom)
	{
		if (!room.inGame) return;
		room.readyDeadlineAt = 0.0;
		room.endDeadlineAt = 0.0;
		room.inGame = false;
		room.matchStarted = false;

		var active = getActivePlayers(room);
		var results:Array<Dynamic> = [];
		for (m in active)
		{
			results.push({
				id: m.id,
				name: m.name,
				bfSide: m.bfSide,
				slotIndex: m.slotIndex,
				skin: m.skin,
				score: m.score,
				misses: m.misses,
				accuracy: m.accuracy,
				sicks: m.sicks,
				goods: m.goods,
				bads: m.bads,
				shits: m.shits,
				maxCombo: m.maxCombo,
				ratingFC: m.ratingFC
			});
		}

		var winCond = room.winCondition;
		results.sort(function(a:Dynamic, b:Dynamic):Int
		{
			var aLeft:Int = (a.ratingFC == 'Left') ? 1 : 0;
			var bLeft:Int = (b.ratingFC == 'Left') ? 1 : 0;
			if (aLeft != bLeft) return aLeft - bLeft;
			var aAcc:Float = a.accuracy;
			var bAcc:Float = b.accuracy;
			var aMiss:Int = a.misses;
			var bMiss:Int = b.misses;
			var aSc:Int = a.score;
			var bSc:Int = b.score;
			if (winCond == 'accuracy')
			{
				if (Math.abs(bAcc - aAcc) > 0.001) return bAcc > aAcc ? 1 : -1;
				if (aMiss != bMiss) return aMiss - bMiss;
				return bSc - aSc;
			}
			if (winCond == 'misses')
			{
				if (aMiss != bMiss) return aMiss - bMiss;
				if (Math.abs(bAcc - aAcc) > 0.001) return bAcc > aAcc ? 1 : -1;
				return bSc - aSc;
			}
			if (bSc != aSc) return bSc - aSc;
			if (Math.abs(bAcc - aAcc) > 0.001) return bAcc > aAcc ? 1 : -1;
			return aMiss - bMiss;
		});

		var bfTeamScore = 0;
		var dadTeamScore = 0;
		for (r in results)
		{
			if (r.bfSide == true) bfTeamScore += Std.int(r.score);
			else dadTeamScore += Std.int(r.score);
		}

		var winnerId = '';
		if (results.length >= 2)
		{
			var r0 = results[0];
			var r1 = results[1];
			var tied = ((r0.ratingFC == 'Left') == (r1.ratingFC == 'Left')
				&& r0.score == r1.score
				&& Math.abs((r0.accuracy : Float) - (r1.accuracy : Float)) <= 0.001
				&& r0.misses == r1.misses);
			winnerId = tied ? 'TIE' : Std.string(r0.id);
		}
		else if (results.length == 1)
		{
			winnerId = Std.string(results[0].id);
		}

		for (cid in room.memberOrder)
		{
			var m = room.members.get(cid);
			if (m == null) continue;
			m.ready = false;
			m.lobbyReady = false;
			m.ended = false;
			m.leftMatch = false;
		}

		broadcastRoom(room, {
			t: 'matchResults',
			song: room.song,
			diff: room.diff,
			modFolder: room.modFolder,
			winCondition: winCond,
			winnerId: winnerId,
			bfTeamScore: bfTeamScore,
			dadTeamScore: dadTeamScore,
			results: results
		});
		broadcastRoom(room, serializeRoomState(room));
	}

	static function checkAllPlayersEnded(room:LanRoom)
	{
		if (!room.inGame) return;
		var active = getActivePlayers(room);
		if (active.length == 0)
		{
			room.inGame = false;
			return;
		}
		var allEnded = true;
		var anyFinishedNormally = false;
		for (m in active)
		{
			if (m.ended)
			{
				if (!m.leftMatch) anyFinishedNormally = true;
			}
			else
			{
				allEnded = false;
			}
		}
		if (allEnded)
		{
			finalizeMatch(room);
		}
		else if (anyFinishedNormally && room.endDeadlineAt <= 0.0)
		{
			room.endDeadlineAt = Sys.time() + END_GRACE_SEC;
		}
	}

	static function leaveRoom(c:LanClient, silent:Bool)
	{
		if (c == null || c.roomId == null || c.roomId.length == 0) return;
		var room = _rooms.get(c.roomId);
		c.roomId = '';
		cancelTransfersForClient(c.id, 'left');
		if (room == null) return;

		var member = room.members.get(c.id);
		var wasHost = (room.hostId == c.id);
		room.members.remove(c.id);
		room.memberOrder.remove(c.id);

		if (room.memberOrder.length == 0)
		{
			cancelTransfersForRoom(room.id, 'room_closed');
			_rooms.remove(room.id);
			return;
		}

		if (wasHost)
		{
			cancelTransfersForRoom(room.id, 'host_left');
			// notify remaining guests before server shutdown
			broadcastRoom(room, {t: 'kicked', reason: 'LAN Host closed the room.'});
			_rooms.remove(room.id);
			return;
		}
		else if (room.songSelectorId == c.id)
		{
			room.songSelectorId = room.hostId;
			pushSystemChat(room, 'Song Selector returned to Host.');
		}
		if (room.songProviderId == c.id || room.songProviderId == null || room.songProviderId.length == 0 || !room.members.exists(room.songProviderId))
		{
			var nextProv = '';
			var hm = room.members.get(room.hostId);
			if (hm != null && hm.modState == 'ready') nextProv = room.hostId;
			else
			{
				for (mid => mm in room.members)
				{
					if (mm != null && mm.modState == 'ready') { nextProv = mid; break; }
				}
			}
			room.songProviderId = nextProv.length > 0 ? nextProv : room.hostId;
		}

		if (!silent && member != null)
			pushSystemChat(room, '${member.name} left the room.');

		if (room.inGame)
		{
			if (!room.matchStarted)
				checkAllPlayersReady(room);
			else
			{
				if (getActivePlayers(room).length <= 1)
					pushSystemChat(room, 'Player disconnected during match.');
				checkAllPlayersEnded(room);
			}
		}

		broadcastRoom(room, serializeRoomState(room));
		if (!room.inGame)
			tryAutoStartMatch(room);
	}

	static function handleJsonMessage(c:LanClient, msg:Dynamic)
	{
		if (msg == null || msg.t == null) return;
		var t = Std.string(msg.t);
		switch (t)
		{
			case 'hello':
				var proto:Int = msg.protocol != null ? Std.int(msg.protocol) : 0;
				if (proto != OnlineManager.PROTOCOL_VERSION)
				{
					sendJson(c, {
						t: 'error',
						code: 'PROTOCOL_MISMATCH',
						message: 'Protocol mismatch (client=$proto, host=${OnlineManager.PROTOCOL_VERSION}). Update Uli Engine to match.'
					});
					return;
				}
				var nm = sanitizeText(msg.name, 24);
				c.name = nm.length > 0 ? nm : ('Player' + c.id.substr(0, 4));
				c.platform = sanitizeText(msg.platform != null ? msg.platform : 'LAN', 16);
				c.version = sanitizeText(msg.version != null ? msg.version : '', 24).toLowerCase();
				if (c.version.startsWith('v')) c.version = c.version.substr(1);
				c.skin = sanitizeText(msg.skin != null ? msg.skin : '', 64);
				c.allowCharSwap = (msg.allowCharSwap != null) ? (msg.allowCharSwap == true) : true;
				sendJson(c, {
					t: 'welcome',
					id: c.id,
					name: c.name,
					protocol: OnlineManager.PROTOCOL_VERSION,
					serverTime: nowEpochMs(),
					onlineCount: countClients(),
					roomCount: countRooms()
				});

			case 'ping':
				var serverTs:Float = nowEpochMs();
				if (msg.lastPing != null && c.roomId.length > 0)
				{
					var pingVal = Std.int(Math.max(0, Math.min(9999, Math.round(OnlineManager.parseFloatField(msg.lastPing, 0)))));
					var room = _rooms.get(c.roomId);
					if (room != null)
					{
						var m = room.members.get(c.id);
						if (m != null && Math.abs(m.ping - pingVal) >= 2)
						{
							m.ping = pingVal;
							broadcastRoom(room, {t: 'pingUpdate', id: c.id, ping: pingVal});
						}
					}
				}
				var clientTs:Float = OnlineManager.parseFloatField(msg.clientTs, OnlineManager.parseFloatField(msg.ts, serverTs));
				sendJson(c, {
					t: 'pong',
					ts: msg.ts != null ? msg.ts : serverTs,
					clientTs: clientTs,
					serverTs: serverTs,
					onlineCount: countClients(),
					roomCount: countRooms()
				});

			case 'setName':
				var nm = sanitizeText(msg.name, 24);
				if (nm.length > 0)
				{
					c.name = nm;
					var room = _rooms.get(c.roomId);
					if (room != null)
					{
						var m = room.members.get(c.id);
						if (m != null)
						{
							m.name = nm;
							broadcastRoom(room, serializeRoomState(room));
						}
					}
				}

			case 'setVoiceConsent':
				c.voiceEnabled = (msg.accepted == true);

			case 'voiceSpeak':
				var room = _rooms.get(c.roomId);
				if (room != null && room.members.exists(c.id))
				{
					var rawLvl:Float = (msg.level != null) ? Std.parseFloat(Std.string(msg.level)) : 0.0;
					var lvl:Float = (!Math.isNaN(rawLvl) && Math.isFinite(rawLvl) && rawLvl > 0.0) ? Math.min(1.0, Math.round(rawLvl * 100) / 100.0) : 0.0;
					for (mid in room.members.keys())
					{
						if (mid == c.id) continue;
						var peer = _clients.get(mid);
						if (peer != null && !peer.closed && peer.upgraded)
							sendJson(peer, {t: 'voiceSpeak', from: c.id, level: lvl});
					}
				}

			case 'voiceOffer':
				var room = _rooms.get(c.roomId);
				if (room != null && room.members.exists(c.id) && Std.isOfType(msg.endpoints, Array))
				{
					var toId:String = (msg.to != null) ? Std.string(msg.to).trim() : '';
					var payload = {t: 'voicePeer', from: c.id, endpoints: msg.endpoints};
					if (toId.length > 0 && toId != c.id && room.members.exists(toId))
					{
						var target = _clients.get(toId);
						if (target != null && !target.closed && target.upgraded) sendJson(target, payload);
					}
					else
					{
						for (mid in room.members.keys())
						{
							if (mid == c.id) continue;
							var peer = _clients.get(mid);
							if (peer != null && !peer.closed && peer.upgraded) sendJson(peer, payload);
						}
					}
				}

			case 'setSkin':
				var sk = sanitizeText(msg.skin != null ? msg.skin : '', 64);
				c.skin = sk;
				if (msg.allowCharSwap != null) c.allowCharSwap = (msg.allowCharSwap == true);
				var room = _rooms.get(c.roomId);
				if (room != null)
				{
					var m = room.members.get(c.id);
					if (m != null)
					{
						m.skin = sk;
						if (msg.allowCharSwap != null) m.allowCharSwap = (msg.allowCharSwap == true);
						m.pickingSkin = false;
						broadcastRoom(room, serializeRoomState(room));
						tryAutoStartMatch(room);
					}
				}

			case 'skinPicking':
				var room = _rooms.get(c.roomId);
				if (room != null)
				{
					var m = room.members.get(c.id);
					if (m != null)
					{
						var pickingVal = (msg.picking == true);
						m.pickingSkin = pickingVal;
						broadcastRoom(room, serializeRoomState(room));
						if (!pickingVal)
							tryAutoStartMatch(room);
					}
				}

			case 'listRooms':
				sendJson(c, {
					t: 'roomList',
					rooms: serializePublicRooms(),
					onlineCount: countClients(),
					roomCount: countRooms()
				});

			case 'createRoom':
				var rName = sanitizeText(msg.roomName != null ? msg.roomName : (c.name + "'s Room"), 36);
				if (rName.length == 0) rName = c.name + "'s Room";
				var normRName = rName.trim().toLowerCase();
				for (existing in _rooms)
				{
					if (existing != null && existing.name != null && existing.name.trim().toLowerCase() == normRName)
					{
						sendJson(c, {t: 'error', code: 'ROOM_NAME_TAKEN', message: 'A room with that name already exists! Choose another name.'});
						return;
					}
				}
				leaveRoom(c, true);
				var roomId = makeRoomCode();
				var maxP:Int = msg.maxPlayers != null ? Std.int(Math.max(2, Math.min(MAX_ROOM_PLAYERS, Std.int(msg.maxPlayers)))) : MAX_ROOM_PLAYERS;
				var winCond:String = (msg.winCondition == 'accuracy' || msg.winCondition == 'misses') ? Std.string(msg.winCondition) : 'score';
				var syncMode = (msg.syncMode == 'full') ? 'full' : 'song';

				var room:LanRoom = {
					id: roomId,
					name: rName,
					version: c.version,
					hostId: c.id,
					songSelectorId: c.id,
					songProviderId: c.id,
					isPrivate: sanitizeText(msg.password != null ? msg.password : '', 24).length > 0,
					password: sanitizeText(msg.password != null ? msg.password : '', 24),
					maxPlayers: maxP,
					noFail: msg.noFail != null ? (msg.noFail == true) : true,
					allowSkins: msg.allowSkins != null ? (msg.allowSkins == true) : true,
					disableModcharts: msg.disableModcharts == true,
					notesOnly: msg.notesOnly == true,
					turnCountdown: (msg.turnCountdown != null) ? (msg.turnCountdown == true) : true,
					fairPlayLock: (msg.fairPlayLock != null) ? (msg.fairPlayLock == true) : false,
					disableShaders: OnlineManager.normalizeShadersPolicy(msg.shadersPolicy != null ? Std.string(msg.shadersPolicy) : null, msg.disableShaders == true) == 'off',
					shadersPolicy: OnlineManager.normalizeShadersPolicy(msg.shadersPolicy != null ? Std.string(msg.shadersPolicy) : null, msg.disableShaders == true),
					sideMode: (msg.sideMode == 'bf' || msg.sideMode == 'dad') ? Std.string(msg.sideMode) : 'auto',
					hasModchart: false,
					modchartInfo: '',
					hostDisableNoteRGB: msg.hostDisableNoteRGB == true,
					hostDisableNoteRGBPixel: msg.hostDisableNoteRGBPixel == true,
					hostColorlessNotes: msg.hostColorlessNotes == true,
					hostDisableSplashRGB: msg.hostDisableSplashRGB == true,
					hostNoteColorScope: (msg.hostNoteColorScope == 'Mods Only' || msg.hostNoteColorScope == 'Base Game Only') ? Std.string(msg.hostNoteColorScope) : 'All',
					winCondition: winCond,
					syncMode: syncMode,
					transferMode: (msg.transferMode == 'direct') ? 'direct' : 'link',
					streamOptimized: msg.streamOptimized == true,
					streamOptExtreme: (msg.streamOptimized == true) && (msg.streamOptExtreme == true),
					inGame: false,
					matchStarted: false,
					song: '',
					songPath: '',
					diff: 'Hard',
					diffList: ['Easy', 'Normal', 'Hard'],
					modFolder: '',
					modTitle: '',
					weekName: '',
					isBaseSong: true,
					isCodename: false,
					isVSlice: false,
					voiceTrack: '',
					portKeys: 0,
					overchart: 0,
					mirrorUrl: '',
					chartHash: '',
					manifest: [],
					manifestTotalBytes: 0,
					memberOrder: [c.id],
					members: new Map(),
					bannedKeys: new Map(),
					chat: [],
					readyDeadlineAt: 0.0,
					endDeadlineAt: 0.0,
					lobbyStageIdx: Std.int(Math.abs(Math.floor(haxe.Timer.stamp() * 1000000.0))) % 8
				};

				room.members.set(c.id, {
					id: c.id,
					name: c.name,
					platform: c.platform,
					isHost: true,
					isSpectator: false,
					bfSide: true,
					slotIndex: 0,
					skin: c.skin,
					allowCharSwap: c.allowCharSwap,
					pickingSkin: false,
					ping: 1,
					modState: 'ready',
					modPercent: 100,
					modMissingFiles: 0,
					modMissingBytes: 0,
					ready: false,
					lobbyReady: false,
					ended: false,
					leftMatch: false,
					score: 0,
					misses: 0,
					accuracy: 100.0,
					sicks: 0,
					goods: 0,
					bads: 0,
					shits: 0,
					maxCombo: 0,
					ratingFC: ''
				});

				_rooms.set(roomId, room);
				c.roomId = roomId;
				_forceImmediateBeacon = true;
				// always send roomState before roomJoined so client's OnlineManager.room is populated when switching to OnlineRoomState
				broadcastRoom(room, serializeRoomState(room));
				sendJson(c, {t: 'roomJoined', roomId: roomId, isHost: true});
				var lanIp = LanDiscovery.getPrimaryLocalIp(false);
				var addrLbl = (boundPort == LanDiscovery.DEFAULT_LAN_PORT) ? lanIp : '$lanIp:$boundPort';
				pushSystemChat(room, 'Local Wi-Fi room ready on $addrLbl (max $maxP players).');

			case 'joinRoom':
				var code = sanitizeText(msg.roomId != null ? msg.roomId : '', 16).toUpperCase();
				var room:LanRoom = (code.length > 0 && code != 'AUTO' && code != 'LAN') ? _rooms.get(code) : null;
				if (room == null)
				{
					// a LAN host only runs one active room at a time
					for (r in _rooms) { room = r; break; }
				}
				if (room == null)
				{
					sendJson(c, {t: 'error', code: 'ROOM_NOT_FOUND', message: 'No active LAN room found on this host.'});
					return;
				}
				if (room.version.length > 0 && c.version.length > 0 && room.version != c.version)
				{
					sendJson(c, {
						t: 'error',
						code: 'VERSION_MISMATCH',
						message: 'Version mismatch: this room is on v${room.version}, but your game is on v${c.version}.'
					});
					return;
				}
				if (room.password.length > 0 && sanitizeText(msg.password != null ? msg.password : '', 24) != room.password)
				{
					sendJson(c, {t: 'error', code: 'WRONG_PASSWORD', message: 'Incorrect room password.'});
					return;
				}
				if (room.inGame)
				{
					sendJson(c, {t: 'error', code: 'MATCH_IN_PROGRESS', message: 'Match already in progress. Wait for it to finish.'});
					return;
				}
				var joinBanName:String = (c.name != null ? c.name.trim().toLowerCase() : '');
				if (room.bannedKeys.exists('id:' + c.id) || (joinBanName.length > 0 && room.bannedKeys.exists('u:' + joinBanName)))
				{
					sendJson(c, {t: 'error', code: 'ROOM_BANNED', message: 'You are banned from this room.'});
					return;
				}

				var activeBeforeJoin = getActivePlayers(room);
				if (activeBeforeJoin.length >= room.maxPlayers)
				{
					sendJson(c, {t: 'error', code: 'ROOM_FULL', message: 'Room is full (${activeBeforeJoin.length}/${room.maxPlayers}).'});
					return;
				}

				leaveRoom(c, true);
				var active = getActivePlayers(room);
				if (active.length >= room.maxPlayers)
				{
					sendJson(c, {t: 'error', code: 'ROOM_FULL', message: 'Room is full (${active.length}/${room.maxPlayers}).'});
					return;
				}
				var isSpectator = false;
				var bfSide = false;
				if (!isSpectator)
				{
					if (room.sideMode == 'bf')
						bfSide = true;
					else if (room.sideMode == 'dad')
						bfSide = false;
					else
					{
						var bfCnt = 0;
						var dadCnt = 0;
						for (m in active) if (m.bfSide) bfCnt++ else dadCnt++;
						bfSide = bfCnt < dadCnt;
					}
				}

				room.memberOrder.push(c.id);
				room.members.set(c.id, {
					id: c.id,
					name: c.name,
					platform: c.platform,
					isHost: false,
					isSpectator: isSpectator,
					bfSide: bfSide,
					slotIndex: 0,
					skin: c.skin,
					allowCharSwap: c.allowCharSwap,
					pickingSkin: false,
					ping: 1,
					modState: room.song.length > 0 ? 'checking' : 'ready',
					modPercent: room.song.length > 0 ? 0 : 100,
					modMissingFiles: 0,
					modMissingBytes: 0,
					ready: false,
					lobbyReady: false,
					ended: false,
					leftMatch: false,
					score: 0,
					misses: 0,
					accuracy: 100.0,
					sicks: 0,
					goods: 0,
					bads: 0,
					shits: 0,
					maxCombo: 0,
					ratingFC: ''
				});

				c.roomId = room.id;
				// send roomState before roomJoined so the joining guest always has OnlineManager.room ready on state switch
				broadcastRoom(room, serializeRoomState(room));
				sendJson(c, {t: 'roomJoined', roomId: room.id, isHost: false});
				for (oldChat in room.chat) sendJson(c, oldChat);
				pushSystemChat(room, '${c.name} joined via Local Wi-Fi${isSpectator ? " as spectator" : ""}.');
				if (room.song.length > 0) sendManifestToClient(room, c);

			case 'leaveRoom':
				leaveRoom(c, false);
				sendJson(c, {t: 'leftRoom'});

			case 'chat':
				var room = _rooms.get(c.roomId);
				if (room == null) return;
				var txt = OnlineManager.limitChatText(sanitizeText(msg.text != null ? msg.text : '', 1600));
				if (txt.length == 0) return;
				var chatObj:Dynamic = {
					t: 'chat',
					from: c.id,
					name: c.name,
					text: txt,
					system: false,
					ts: nowEpochMs()
				};
				room.chat.push(chatObj);
				if (room.chat.length > MAX_CHAT_HISTORY) room.chat.shift();
				broadcastRoom(room, chatObj);

			case 'swapSide':
				var room = _rooms.get(c.roomId);
				if (room == null || room.inGame) return;
				if (room.sideMode == 'bf' || room.sideMode == 'dad') return;
				var me = room.members.get(c.id);
				if (me == null || me.isSpectator) return;
				// independent side toggle: move only the requesting player, never force-swapping another player
				me.bfSide = !me.bfSide;
				broadcastRoom(room, serializeRoomState(room));

			case 'updateRoom':
				var room = _rooms.get(c.roomId);
				if (room == null || room.hostId != c.id || room.inGame) return;
				if (msg.isPrivate != null) room.isPrivate = (msg.isPrivate == true);
				if (msg.noFail != null) room.noFail = (msg.noFail == true);
				if (msg.allowSkins != null) room.allowSkins = (msg.allowSkins == true);
				if (msg.disableModcharts != null) room.disableModcharts = (msg.disableModcharts == true);
				if (msg.notesOnly != null) room.notesOnly = (msg.notesOnly == true);
				if (msg.transferMode != null) room.transferMode = (Std.string(msg.transferMode) == 'direct') ? 'direct' : 'link';
				if (msg.turnCountdown != null) room.turnCountdown = (msg.turnCountdown == true);
				if (msg.fairPlayLock != null) room.fairPlayLock = (msg.fairPlayLock == true);
				if (msg.shadersPolicy != null)
				{
					room.shadersPolicy = OnlineManager.normalizeShadersPolicy(Std.string(msg.shadersPolicy), null);
					room.disableShaders = (room.shadersPolicy == 'off');
				}
				else if (msg.disableShaders != null)
				{
					room.disableShaders = (msg.disableShaders == true);
					room.shadersPolicy = room.disableShaders ? 'off' : 'on';
				}
				if (msg.sideMode == 'auto' || msg.sideMode == 'bf' || msg.sideMode == 'dad')
				{
					room.sideMode = Std.string(msg.sideMode);
					if (room.sideMode == 'bf' || room.sideMode == 'dad')
					{
						var forcedBf = (room.sideMode == 'bf');
						for (m in room.members)
							if (m != null && !m.isSpectator) m.bfSide = forcedBf;
						reassignSlots(room);
					}
				}
				if (msg.hostDisableNoteRGB != null) room.hostDisableNoteRGB = (msg.hostDisableNoteRGB == true);
				if (msg.hostDisableNoteRGBPixel != null) room.hostDisableNoteRGBPixel = (msg.hostDisableNoteRGBPixel == true);
				if (msg.hostColorlessNotes != null) room.hostColorlessNotes = (msg.hostColorlessNotes == true);
				if (msg.hostDisableSplashRGB != null) room.hostDisableSplashRGB = (msg.hostDisableSplashRGB == true);
				if (msg.hostNoteColorScope == 'All' || msg.hostNoteColorScope == 'Mods Only' || msg.hostNoteColorScope == 'Base Game Only')
					room.hostNoteColorScope = Std.string(msg.hostNoteColorScope);
				if (msg.overchart != null)
				{
					var ocStart = Std.int(Math.round(OnlineManager.parseFloatField(msg.overchart, 0)));
					room.overchart = (ocStart >= 1 && ocStart <= 3) ? ocStart : 0;
				}
				if (msg.streamOptimized != null) room.streamOptimized = (msg.streamOptimized == true);
				if (msg.streamOptExtreme != null) room.streamOptExtreme = room.streamOptimized && (msg.streamOptExtreme == true);
				if (!room.streamOptimized) room.streamOptExtreme = false;
				if (msg.syncMode == 'full' || msg.syncMode == 'song') room.syncMode = Std.string(msg.syncMode);
				if (msg.winCondition == 'score' || msg.winCondition == 'accuracy' || msg.winCondition == 'misses')
					room.winCondition = Std.string(msg.winCondition);
				if (msg.maxPlayers != null)
					room.maxPlayers = Std.int(Math.max(2, Math.min(MAX_ROOM_PLAYERS, Std.int(msg.maxPlayers))));
				if (msg.roomName != null)
				{
					var rn = sanitizeText(msg.roomName, 36);
					if (rn.length > 0) room.name = rn;
				}
				if (msg.password != null)
				{
					var nextPass = sanitizeText(msg.password, 24);
					room.isPrivate = (nextPass.length > 0);
					if (nextPass != room.password)
					{
						var hadPass = room.password.length > 0;
						room.password = nextPass;
						_forceImmediateBeacon = true;
						if (nextPass.length > 0)
							pushSystemChat(room, hadPass ? 'Host updated the room password.' : 'Host set a room password.');
						else if (hadPass)
							pushSystemChat(room, 'Host removed the room password (room is now open).');
					}
				}
				broadcastRoom(room, serializeRoomState(room));

			case 'setSongSelector':
				var room = _rooms.get(c.roomId);
				if (room == null || room.hostId != c.id || room.inGame) return;
				var targetId = sanitizeText(msg.targetId != null ? msg.targetId : '', 32);
				if (targetId.length == 0 || targetId == room.hostId || targetId == room.songSelectorId)
				{
					room.songSelectorId = room.hostId;
					pushSystemChat(room, '${c.name} reclaimed Song Selector.');
				}
				else
				{
					var target = room.members.get(targetId);
					if (target == null || target.isSpectator) return;
					room.songSelectorId = target.id;
					pushSystemChat(room, '${c.name} gave Song Picker to ${target.name}.');
				}
				broadcastRoom(room, serializeRoomState(room));

			case 'transferHost':
				sendJson(c, {t: 'error', code: 'LAN_HOST_LOCKED', message: 'Host transfer is unavailable in Local Wi-Fi mode. Use Song Picker to delegate song selection.'});

			case 'kickPlayer':
				var room = _rooms.get(c.roomId);
				if (room == null || room.hostId != c.id) return;
				if (room.inGame)
				{
					sendJson(c, {t: 'error', code: 'MATCH_IN_PROGRESS', message: 'Cannot kick players during an active match.'});
					return;
				}
				var targetId = sanitizeText(msg.targetId != null ? msg.targetId : '', 32);
				if (targetId.length == 0 || targetId == c.id) return;
				var targetMember = room.members.get(targetId);
				var targetClient = _clients.get(targetId);
				if (targetMember == null) return;
				var targetName = targetMember.name;
				cancelTransfersForClient(targetId, 'kicked');
				room.members.remove(targetId);
				room.memberOrder.remove(targetId);
				if (targetClient != null)
				{
					targetClient.roomId = '';
					sendJson(targetClient, {t: 'kicked', reason: 'You were kicked from the room by ${c.name}.'});
				}
				if (room.songSelectorId == targetId) room.songSelectorId = room.hostId;
				pushSystemChat(room, '$targetName was kicked by ${c.name}.');
				broadcastRoom(room, serializeRoomState(room));
				tryAutoStartMatch(room);

			case 'banPlayer':
				var room = _rooms.get(c.roomId);
				if (room == null || room.hostId != c.id) return;
				if (room.inGame)
				{
					sendJson(c, {t: 'error', code: 'MATCH_IN_PROGRESS', message: 'Cannot ban players during an active match.'});
					return;
				}
				var targetId = sanitizeText(msg.targetId != null ? msg.targetId : '', 32);
				if (targetId.length == 0 || targetId == c.id) return;
				var targetMember = room.members.get(targetId);
				var targetClient = _clients.get(targetId);
				if (targetMember == null) return;
				var targetName = targetMember.name;
				room.bannedKeys.set('id:' + targetId, true);
				if (targetName != null && targetName.trim().length > 0)
					room.bannedKeys.set('u:' + targetName.trim().toLowerCase(), true);
				cancelTransfersForClient(targetId, 'banned');
				room.members.remove(targetId);
				room.memberOrder.remove(targetId);
				if (targetClient != null)
				{
					targetClient.roomId = '';
					sendJson(targetClient, {t: 'kicked', banned: true, reason: 'You were banned from this room by ${c.name}.'});
				}
				if (room.songSelectorId == targetId) room.songSelectorId = room.hostId;
				pushSystemChat(room, '$targetName was banned from the room by ${c.name}.');
				broadcastRoom(room, serializeRoomState(room));
				tryAutoStartMatch(room);

			case 'setLobbyReady':
				var room = _rooms.get(c.roomId);
				if (room == null || room.inGame) return;
				var m = room.members.get(c.id);
				if (m == null || m.isSpectator) return;
				var readyVal = (msg.ready == true);
				m.lobbyReady = readyVal;
				broadcastRoom(room, serializeRoomState(room));
				if (readyVal)
					tryAutoStartMatch(room);

			case 'lobbyPose':
				var room = _rooms.get(c.roomId);
				if (room == null || room.inGame) return;
				var m = room.members.get(c.id);
				if (m == null || m.isSpectator) return;
				var dir:Int = msg.dir != null ? Std.int(msg.dir) : -2;
				if (dir < -1 || dir > 3) return;
				broadcastRoom(room, {t: 'lobbyPose', from: c.id, dir: dir, hold: msg.hold == true, miss: msg.miss == true}, c.id);

			case 'lobbyEmote':
				var room = _rooms.get(c.roomId);
				if (room == null || room.inGame) return;
				var m = room.members.get(c.id);
				if (m == null || m.isSpectator) return;
				var anim:String = sanitizeText(msg.anim != null ? Std.string(msg.anim) : '', 48);
				if (anim.length == 0) return;
				broadcastRoom(room, {t: 'lobbyEmote', from: c.id, anim: anim}, c.id);

			case 'lobbyMove':
				var room = _rooms.get(c.roomId);
				if (room == null || room.inGame) return;
				var m = room.members.get(c.id);
				if (m == null || m.isSpectator) return;
				var ox:Int = msg.ox != null ? Std.int(Math.max(-420, Math.min(420, Std.int(msg.ox)))) : 0;
				var oy:Int = msg.oy != null ? Std.int(Math.max(-240, Math.min(240, Std.int(msg.oy)))) : 0;
				broadcastRoom(room, {t: 'lobbyMove', from: c.id, ox: ox, oy: oy}, c.id);

			case 'selectSong':
				var room = _rooms.get(c.roomId);
				if (room == null || room.inGame) return;
				if (room.hostId != c.id && room.songSelectorId != c.id) return;

				cancelTransfersForRoom(room.id, 'song_changed');

				room.songProviderId = c.id;
				room.song = sanitizeText(msg.song != null ? msg.song : '', 96);
				room.songPath = sanitizeText(msg.songPath != null ? msg.songPath : '', 96);
				var diffStr = sanitizeText(msg.diff != null ? msg.diff : 'Hard', 32);
				room.diff = diffStr.length > 0 ? diffStr : 'Hard';
				var dList:Array<String> = [];
				if (Std.isOfType(msg.diffList, Array))
				{
					for (d in (cast msg.diffList : Array<Dynamic>))
					{
						var ds = sanitizeText(d, 32);
						if (ds.length > 0 && dList.length < 16) dList.push(ds);
					}
				}
				room.diffList = dList.length > 0 ? dList : ['Easy', 'Normal', 'Hard'];
				room.modFolder = sanitizeText(msg.modFolder != null ? msg.modFolder : '', 96);
				var mt = sanitizeText(msg.modTitle != null ? msg.modTitle : (room.modFolder.length > 0 ? room.modFolder : 'Base Game'), 96);
				room.modTitle = mt.length > 0 ? mt : 'Base Game';
				room.weekName = sanitizeText(msg.weekName != null ? msg.weekName : '', 96);
				room.isBaseSong = msg.isBaseSong == true;
				room.isCodename = msg.isCodename == true;
				room.isVSlice = msg.isVSlice == true;
				room.voiceTrack = sanitizeText(msg.voiceTrack != null ? msg.voiceTrack : '', 32).toLowerCase();
				var pkRaw:Int = (msg.portKeys != null) ? Std.int(Math.round(OnlineManager.parseFloatField(msg.portKeys, 0))) : 0;
				room.portKeys = (pkRaw >= 1 && pkRaw <= 9) ? pkRaw : 0;
				var ocRaw:Int = (msg.overchart != null) ? Std.int(Math.round(OnlineManager.parseFloatField(msg.overchart, 0))) : 0;
				room.overchart = (ocRaw >= 1 && ocRaw <= 3) ? ocRaw : 0;
				room.mirrorUrl = msg.mirrorUrl != null ? online.mods.GameBananaClient.sanitizeExternalMirrorUrl(Std.string(msg.mirrorUrl)) : '';
				var rawCh = msg.chartHash != null ? Std.string(msg.chartHash).trim().toLowerCase() : '';
				room.chartHash = (~/^[a-f0-9]{64}$/.match(rawCh)) ? rawCh : '';
				room.hasModchart = msg.hasModchart == true;
				room.modchartInfo = sanitizeText(msg.modchartInfo != null ? msg.modchartInfo : '', 96);
				if (msg.syncMode == 'full' || msg.syncMode == 'song') room.syncMode = Std.string(msg.syncMode);
				if (msg.streamOptimized != null) room.streamOptimized = (msg.streamOptimized == true);
				if (msg.streamOptExtreme != null) room.streamOptExtreme = room.streamOptimized && (msg.streamOptExtreme == true);
				if (!room.streamOptimized) room.streamOptExtreme = false;

				var cleanManifest:Array<LanManifestItem> = [];
				var totalBytes = 0;
				if (Std.isOfType(msg.manifest, Array))
				{
					for (entry in (cast msg.manifest : Array<Dynamic>))
					{
						if (cleanManifest.length >= MAX_MANIFEST_FILES) break;
						if (entry == null || entry.p == null) continue;
						var pStr = Std.string(entry.p);
						if (!OnlineModSync.isSafeRelativePath(pStr)) continue;
						var sz:Int = entry.s != null ? Std.int(Math.max(0, Std.int(entry.s))) : 0;
						if (sz > MAX_SINGLE_FILE_BYTES) continue;
						if (totalBytes + sz > MAX_MANIFEST_TOTAL_BYTES) continue;
						cleanManifest.push({
							p: pStr,
							s: sz,
							c: entry.c != null ? Std.string(entry.c).substr(0, 16) : ''
						});
						totalBytes += sz;
					}
				}
				room.manifest = cleanManifest;
				room.manifestTotalBytes = totalBytes;

				for (cid in room.memberOrder)
				{
					var m = room.members.get(cid);
					if (m == null) continue;
					m.lobbyReady = false;
					if (m.id == room.songProviderId)
					{
						m.modState = 'ready';
						m.modPercent = 100;
						m.modMissingFiles = 0;
						m.modMissingBytes = 0;
					}
					else
					{
						m.modState = 'checking';
						m.modPercent = 0;
						m.modMissingFiles = 0;
						m.modMissingBytes = 0;
					}
				}

				broadcastRoom(room, serializeRoomState(room));
				for (cid in room.memberOrder)
				{
					if (cid == room.songProviderId) continue;
					var guest = _clients.get(cid);
					if (guest != null) sendManifestToClient(room, guest);
				}
				var modeTag = room.isBaseSong ? 'Base Game' : room.modTitle;
				pushSystemChat(room, '${c.name} selected: ${room.song} [${room.diff}] ($modeTag)');

			case 'modStatus':
				var room = _rooms.get(c.roomId);
				if (room == null) return;
				var m = room.members.get(c.id);
				if (m == null) return;
				var st:String = msg.state != null ? Std.string(msg.state) : 'checking';
				if (st != 'ready' && st != 'checking' && st != 'need_confirm' && st != 'downloading' && st != 'missing_base' && st != 'declined' && st != 'error')
					st = 'checking';
				m.modState = st;
				if (msg.percent != null) m.modPercent = Std.int(Math.max(0, Math.min(100, Math.round(OnlineManager.parseFloatField(msg.percent, 0)))));
				if (msg.missingFiles != null) m.modMissingFiles = Std.int(Math.max(0, Std.int(msg.missingFiles)));
				if (msg.missingBytes != null) m.modMissingBytes = Std.int(Math.max(0, Std.int(msg.missingBytes)));
				if (st == 'ready')
				{
					m.modPercent = 100;
					m.modMissingFiles = 0;
					m.modMissingBytes = 0;
				}
				broadcastRoom(room, serializeRoomState(room));
				if (st == 'ready')
					tryAutoStartMatch(room);

			case 'resyncSong':
				var room = _rooms.get(c.roomId);
				if (room == null || room.inGame || room.song == null || room.song.length == 0) return;
				var m = room.members.get(c.id);
				if (m == null) return;
				var providerId = room.songProviderId.length > 0 ? room.songProviderId : room.hostId;
				if (c.id == providerId)
				{
					if (m.modState != 'ready')
					{
						m.modState = 'ready';
						m.modPercent = 100;
						m.modMissingFiles = 0;
						m.modMissingBytes = 0;
						broadcastRoom(room, serializeRoomState(room));
					}
					return;
				}
				cancelTransfersForClient(c.id, 'resync');
				m.modState = 'checking';
				m.modPercent = 0;
				m.modMissingFiles = 0;
				m.modMissingBytes = 0;
				broadcastRoom(room, serializeRoomState(room));
				sendManifestToClient(room, c);

			case 'modRequest':
				var room = _rooms.get(c.roomId);
				if (room == null) return;
				var providerId = room.songProviderId.length > 0 ? room.songProviderId : room.hostId;
				if (c.id == providerId) return;
				var provider = _clients.get(providerId);
				if (provider == null) return;

				cancelTransfersForClient(c.id, 'replaced');
				var indices:Array<Int> = [];
				if (Std.isOfType(msg.files, Array))
				{
					for (rawIdx in (cast msg.files : Array<Dynamic>))
					{
						var idx = Std.int(rawIdx);
						if (idx >= 0 && idx < room.manifest.length) indices.push(idx);
					}
				}
				if (indices.length == 0)
				{
					var m = room.members.get(c.id);
					if (m != null)
					{
						m.modState = 'ready';
						m.modPercent = 100;
						broadcastRoom(room, serializeRoomState(room));
					}
					return;
				}

				var reqBytes = 0;
				for (idx in indices) reqBytes += room.manifest[idx].s;
				var tid = 't_' + makeId(8);
				_transfers.set(tid, {
					transferId: tid,
					roomId: room.id,
					hostId: providerId,
					guestId: c.id,
					indices: indices,
					totalBytes: reqBytes,
					remainingBytes: reqBytes,
					createdAt: Sys.time()
				});

				var m = room.members.get(c.id);
				if (m != null)
				{
					m.modState = 'downloading';
					m.modPercent = 0;
				}
				sendJson(c, {
					t: 'modTransferStarted',
					transferId: tid,
					modFolder: room.modFolder,
					fileCount: indices.length,
					syncMode: room.syncMode,
					transferMode: room.transferMode != null ? room.transferMode : 'link',
					streamOptimized: room.streamOptimized,
					streamOptExtreme: room.streamOptExtreme,
					isBaseSong: room.isBaseSong
				});
				sendJson(provider, {
					t: 'modUploadStart',
					transferId: tid,
					guestId: c.id,
					guestName: c.name,
					modFolder: room.modFolder,
					syncMode: room.syncMode,
					transferMode: room.transferMode != null ? room.transferMode : 'link',
					streamOptimized: room.streamOptimized,
					streamOptExtreme: room.streamOptExtreme,
					files: indices
				});
				broadcastRoom(room, serializeRoomState(room));
				pushSystemChat(room, 'Syncing ${indices.length} files from ${provider.name} to ${c.name}...');

			case 'modAck':
				var tid = msg.transferId != null ? Std.string(msg.transferId) : '';
				var tr = _transfers.get(tid);
				if (tr == null || tr.guestId != c.id) return;
				var host = _clients.get(tr.hostId);
				if (host != null)
				{
					sendJson(host, {
						t: 'modAck',
						transferId: tid,
						seq: msg.seq != null ? Std.int(msg.seq) : 0,
						receivedBytes: msg.receivedBytes != null ? Std.int(msg.receivedBytes) : 0,
						percent: msg.percent != null ? Std.int(msg.percent) : 0
					});
				}
				if (msg.percent != null && c.roomId.length > 0)
				{
					var room = _rooms.get(c.roomId);
					if (room != null)
					{
						var m = room.members.get(c.id);
						if (m != null)
						{
							var pct = Std.int(Math.max(0, Math.min(100, Math.round(OnlineManager.parseFloatField(msg.percent, 0)))));
							if (Math.abs(m.modPercent - pct) >= 2 || pct == 100)
							{
								m.modPercent = pct;
								broadcastRoom(room, {t: 'modProgress', id: c.id, percent: pct});
							}
						}
					}
				}

			case 'modComplete':
				var tid = msg.transferId != null ? Std.string(msg.transferId) : '';
				var tr = _transfers.get(tid);
				if (tr == null || (tr.hostId != c.id && tr.guestId != c.id)) return;
				if (tr.hostId == c.id)
				{
					var guest = _clients.get(tr.guestId);
					if (guest != null) sendJson(guest, {t: 'modUploadDone', transferId: tid});
				}
				else
				{
					var host = _clients.get(tr.hostId);
					if (host != null) sendJson(host, {t: 'modGuestDone', transferId: tid});
					_transfers.remove(tid);
					var room = _rooms.get(c.roomId);
					if (room != null)
					{
						var m = room.members.get(c.id);
						if (m != null)
						{
							m.modState = 'ready';
							m.modPercent = 100;
							m.modMissingFiles = 0;
							m.modMissingBytes = 0;
							broadcastRoom(room, serializeRoomState(room));
							pushSystemChat(room, '${c.name} is ready!');
						}
					}
				}

			case 'modCancel':
				var tid = msg.transferId != null ? Std.string(msg.transferId) : '';
				var tr = _transfers.get(tid);
				if (tr == null || (tr.hostId != c.id && tr.guestId != c.id)) return;
				var otherId = tr.hostId == c.id ? tr.guestId : tr.hostId;
				var other = _clients.get(otherId);
				if (other != null) sendJson(other, {t: 'modCancel', transferId: tid, reason: sanitizeText(msg.reason != null ? msg.reason : 'cancelled', 64)});
				_transfers.remove(tid);
				var room = _rooms.get(c.roomId);
				if (room != null)
				{
					var guest = room.members.get(tr.guestId);
					if (guest != null && guest.modState == 'downloading')
					{
						guest.modState = 'declined';
						guest.modPercent = 0;
						broadcastRoom(room, serializeRoomState(room));
					}
				}

			case 'startMatch':
				var room = _rooms.get(c.roomId);
				if (room == null || room.hostId != c.id || room.inGame) return;
				if (room.song.length == 0)
				{
					sendJson(c, {t: 'error', code: 'NO_SONG', message: 'Please select a song first!'});
					return;
				}
				var active = getActivePlayers(room);
				var pickingNames:Array<String> = [];
				var notReadyNames:Array<String> = [];
				var unreadyGuests:Array<String> = [];
				for (m in active)
				{
					if (m.pickingSkin) pickingNames.push(m.name);
					if (m.modState != 'ready') notReadyNames.push('${m.name} (${m.modState})');
					if (!m.isHost && !m.lobbyReady) unreadyGuests.push(m.name);
				}
				if (pickingNames.length > 0)
				{
					sendJson(c, {t: 'error', code: 'PICKING_SKIN', message: 'Wait until ' + pickingNames.join(', ') + ' finishes choosing a skin!'});
					return;
				}
				if (notReadyNames.length > 0)
				{
					sendJson(c, {t: 'error', code: 'PLAYERS_NOT_READY', message: 'Waiting for players to sync: ' + notReadyNames.join(', ')});
					return;
				}
				if (unreadyGuests.length > 0)
				{
					sendJson(c, {t: 'error', code: 'PLAYERS_NOT_LOBBY_READY', message: 'Waiting for players to mark Ready: ' + unreadyGuests.join(', ')});
					return;
				}

				if (msg.sideMode == 'auto' || msg.sideMode == 'bf' || msg.sideMode == 'dad')
					room.sideMode = Std.string(msg.sideMode);
				if (room.sideMode == 'bf' || room.sideMode == 'dad')
				{
					var forcedBf = (room.sideMode == 'bf');
					for (m in active) m.bfSide = forcedBf;
				}
				else if (active.length == 2 && active[0].bfSide == active[1].bfSide)
				{
					active[1].bfSide = !active[0].bfSide;
				}
				reassignSlots(room);
				if (msg.hostDisableNoteRGB != null) room.hostDisableNoteRGB = (msg.hostDisableNoteRGB == true);
				if (msg.hostDisableNoteRGBPixel != null) room.hostDisableNoteRGBPixel = (msg.hostDisableNoteRGBPixel == true);
				if (msg.hostColorlessNotes != null) room.hostColorlessNotes = (msg.hostColorlessNotes == true);
				if (msg.hostDisableSplashRGB != null) room.hostDisableSplashRGB = (msg.hostDisableSplashRGB == true);
				if (msg.hostNoteColorScope == 'All' || msg.hostNoteColorScope == 'Mods Only' || msg.hostNoteColorScope == 'Base Game Only')
					room.hostNoteColorScope = Std.string(msg.hostNoteColorScope);
				if (msg.overchart != null)
				{
					var ocStart = Std.int(Math.round(OnlineManager.parseFloatField(msg.overchart, 0)));
					room.overchart = (ocStart >= 1 && ocStart <= 3) ? ocStart : 0;
				}
				launchMatch(room, active);

			case 'playerReady':
				var room = _rooms.get(c.roomId);
				if (room == null || !room.inGame) return;
				var m = room.members.get(c.id);
				if (m == null) return;
				m.ready = true;
				var active = getActivePlayers(room);
				var readyCount = 0;
				for (p in active) if (p.ready) readyCount++;
				broadcastRoom(room, {t: 'readyProgress', readyCount: readyCount, totalCount: active.length});
				checkAllPlayersReady(room);

			case 'noteHit', 'noteMiss', 'strumPlay', 'charPlay':
				var room = _rooms.get(c.roomId);
				if (room == null || !room.inGame) return;
				var m = room.members.get(c.id);
				if (m == null || m.isSpectator) return;
				if (t == 'noteHit' || t == 'noteMiss')
				{
					if (msg.score != null) m.score = Math.round(OnlineManager.parseFloatField(msg.score, m.score));
					if (msg.misses != null) m.misses = Math.round(OnlineManager.parseFloatField(msg.misses, m.misses));
					if (msg.acc != null) m.accuracy = OnlineManager.parseFloatField(msg.acc, m.accuracy);
					if (msg.maxCombo != null) m.maxCombo = Std.int(Math.max(m.maxCombo, Math.round(OnlineManager.parseFloatField(msg.maxCombo, 0))));
					if (msg.sicks != null) m.sicks = Math.round(OnlineManager.parseFloatField(msg.sicks, m.sicks));
					if (msg.goods != null) m.goods = Math.round(OnlineManager.parseFloatField(msg.goods, m.goods));
					if (msg.bads != null) m.bads = Math.round(OnlineManager.parseFloatField(msg.bads, m.bads));
					if (msg.shits != null) m.shits = Math.round(OnlineManager.parseFloatField(msg.shits, m.shits));
				}
				Reflect.setField(msg, 'from', c.id);
				Reflect.setField(msg, 'bfSide', m.bfSide);
				Reflect.setField(msg, 'slotIndex', m.slotIndex);
				broadcastRoom(room, msg, c.id);

			case 'clockSync':
				var room = _rooms.get(c.roomId);
				if (room == null || !room.inGame || !room.matchStarted || room.hostId != c.id) return;
				var pos:Float = OnlineManager.parseFloatField(msg.pos, -1.0);
				if (pos < 0) return;
				var hostMember = room.members.get(c.id);
				var nowTs:Float = nowEpochMs();
				var srvTs:Float = OnlineManager.parseFloatField(msg.serverTs, nowTs);
				if (srvTs <= 1000000000000.0) srvTs = nowTs;
				broadcastRoom(room, {
					t: 'clockSync',
					pos: pos,
					serverTs: srvTs,
					hostPing: hostMember != null ? hostMember.ping : 0,
					ts: nowTs
				}, c.id);

			case 'mechKey':
				var room = _rooms.get(c.roomId);
				if (room == null || !room.inGame) return;
				var m = room.members.get(c.id);
				if (m == null || m.isSpectator) return;
				var rawKey = sanitizeText(msg.key != null ? msg.key : '', 16).toUpperCase();
				if (rawKey != 'SPACE' && rawKey != 'SHIFT') return;
				broadcastRoom(room, {
					t: 'mechKey',
					from: c.id,
					bfSide: m.bfSide,
					slotIndex: m.slotIndex,
					key: rawKey
				}, c.id);

			case 'fpsUpdate':
				var room = _rooms.get(c.roomId);
				if (room == null || !room.inGame) return;
				var m = room.members.get(c.id);
				if (m == null || m.isSpectator) return;
				var fpsVal = Std.int(Math.max(0, Math.min(9999, Math.round(OnlineManager.parseFloatField(msg.fps, 0)))));
				broadcastRoom(room, {
					t: 'fpsUpdate',
					from: c.id,
					fps: fpsVal
				}, c.id);

			case 'playerEnded':
				var room = _rooms.get(c.roomId);
				if (room == null || !room.inGame) return;
				var m = room.members.get(c.id);
				if (m == null || m.isSpectator) return;
				if (msg.score != null) m.score = Math.round(OnlineManager.parseFloatField(msg.score, m.score));
				if (msg.misses != null) m.misses = Math.round(OnlineManager.parseFloatField(msg.misses, m.misses));
				if (msg.accuracy != null) m.accuracy = OnlineManager.parseFloatField(msg.accuracy, m.accuracy);
				if (msg.sicks != null) m.sicks = Math.round(OnlineManager.parseFloatField(msg.sicks, m.sicks));
				if (msg.goods != null) m.goods = Math.round(OnlineManager.parseFloatField(msg.goods, m.goods));
				if (msg.bads != null) m.bads = Math.round(OnlineManager.parseFloatField(msg.bads, m.bads));
				if (msg.shits != null) m.shits = Math.round(OnlineManager.parseFloatField(msg.shits, m.shits));
				if (msg.maxCombo != null) m.maxCombo = Math.round(OnlineManager.parseFloatField(msg.maxCombo, m.maxCombo));
				if (msg.ratingFC != null) m.ratingFC = sanitizeText(msg.ratingFC, 16);
				var isLeft = (msg.leftMatch == true || m.ratingFC == 'Left');
				m.ended = true;
				m.leftMatch = isLeft;
				if (isLeft)
				{
					m.ready = true;
					pushSystemChat(room, '${m.name} returned to lobby.');
					if (!room.matchStarted)
						checkAllPlayersReady(room);
				}
				checkAllPlayersEnded(room);

			case 'returnLobby':
				var room = _rooms.get(c.roomId);
				if (room == null || !room.inGame || room.hostId != c.id) return;
				var hostMember = room.members.get(c.id);
				var active = getActivePlayers(room);
				var hostIsActivePlayer:Bool = (hostMember != null && !hostMember.isSpectator && !hostMember.leftMatch);
				var hasOpponentPlaying = false;
				if (room.matchStarted && hostIsActivePlayer)
				{
					for (m in active)
					{
						if (m.id != c.id && !m.leftMatch)
						{
							hasOpponentPlaying = true;
							break;
						}
					}
				}
				if (hasOpponentPlaying)
				{
					hostMember.ended = true;
					hostMember.leftMatch = true;
					hostMember.ratingFC = 'Left';
					pushSystemChat(room, '${hostMember.name} returned to lobby — opponent wins!');
					finalizeMatch(room);
					return;
				}
				room.readyDeadlineAt = 0.0;
				room.endDeadlineAt = 0.0;
				room.inGame = false;
				room.matchStarted = false;
				for (cid in room.memberOrder)
				{
					var m = room.members.get(cid);
					if (m != null) { m.ready = false; m.lobbyReady = false; m.ended = false; m.leftMatch = false; }
				}
				broadcastRoom(room, {t: 'returnLobby', reason: 'Host returned to lobby.'});
				broadcastRoom(room, serializeRoomState(room));
		}
	}

	static function handleBinaryMessage(c:LanClient, data:Bytes)
	{
		if (data == null || data.length < 4 || data.length > MAX_BINARY_CHUNK_BYTES) return;
		var op:Int = data.get(0);
		if (op == 0x02 || op == 0x03)
		{
			// low-latency IMA-ADPCM voice frame relay to consenting room members
			if (!c.voiceEnabled || data.length < 8 || data.length > 384) return;
			if (c.roomId == null || c.roomId.length == 0) return;
			var room = _rooms.get(c.roomId);
			if (room == null || !room.members.exists(c.id)) return;
			var idBytes = Bytes.ofString(c.id);
			if (idBytes.length == 0 || idBytes.length > 48) return;

			if (op == 0x03)
			{
				var tCount:Int = data.get(1);
				if (tCount < 1 || tCount > 16) return;
				var pos = 2;
				var targets:Array<String> = [];
				for (_ in 0...tCount)
				{
					if (pos >= data.length) return;
					var tLen:Int = data.get(pos++);
					if (tLen < 1 || tLen > 48 || pos + tLen > data.length) return;
					targets.push(data.getString(pos, tLen));
					pos += tLen;
				}
				var pLen:Int = data.length - pos;
				if (pLen < 10 || pLen > 180) return;
				var out = Bytes.alloc(2 + idBytes.length + pLen);
				out.set(0, 0x02);
				out.set(1, idBytes.length);
				out.blit(2, idBytes, 0, idBytes.length);
				out.blit(2 + idBytes.length, data, pos, pLen);
				var frame = encodeServerFrame(0x02, out);
				for (tid in targets)
				{
					if (tid == c.id || !room.members.exists(tid)) continue;
					var peer = _clients.get(tid);
					if (peer == null || peer.closed || !peer.upgraded || !peer.voiceEnabled) continue;
					if (peer.txQueuedBytes > 131072) continue;
					queueRaw(peer, frame);
				}
				return;
			}

			var out = Bytes.alloc(2 + idBytes.length + (data.length - 1));
			out.set(0, 0x02);
			out.set(1, idBytes.length);
			out.blit(2, idBytes, 0, idBytes.length);
			out.blit(2 + idBytes.length, data, 1, data.length - 1);
			var frame = encodeServerFrame(0x02, out);
			for (mid in room.members.keys())
			{
				if (mid == c.id) continue;
				var peer = _clients.get(mid);
				if (peer == null || peer.closed || !peer.upgraded || !peer.voiceEnabled) continue;
				if (peer.txQueuedBytes > 131072) continue;
				queueRaw(peer, frame);
			}
			return;
		}
		if (op != 0x01) return;
		var tidLen:Int = data.get(1);
		if (tidLen <= 0 || 2 + tidLen > data.length) return;
		var tid = data.getString(2, tidLen);
		var tr = _transfers.get(tid);
		if (tr == null || tr.hostId != c.id) return;
		var guest = _clients.get(tr.guestId);
		if (guest == null || guest.closed || !guest.upgraded) return;
		if (guest.txQueuedBytes > MAX_CLIENT_TX_QUEUE_BYTES) return;
		tr.remainingBytes = Std.int(Math.max(0, tr.remainingBytes - data.length));
		sendFrame(guest, 0x02, data);
	}

	static function findHeaderEnd(buf:Bytes, len:Int):Int
	{
		var i = 0;
		while (i + 3 < len)
		{
			if (buf.get(i) == 13 && buf.get(i + 1) == 10 && buf.get(i + 2) == 13 && buf.get(i + 3) == 10)
				return i + 4;
			i++;
		}
		return -1;
	}

	static inline function compactRx(c:LanClient)
	{
		if (c.rxHead > 0)
		{
			var rem:Int = c.rxLen - c.rxHead;
			if (rem > 0) c.rxBuf.blit(0, c.rxBuf, c.rxHead, rem);
			c.rxLen = rem;
			c.rxHead = 0;
		}
	}

	static function appendRx(c:LanClient, src:Bytes, count:Int)
	{
		if (c.rxHead > 0 && c.rxLen + count > c.rxBuf.length)
			compactRx(c);
		if (c.rxLen + count > c.rxBuf.length)
		{
			var newCap = c.rxBuf.length * 2;
			while (newCap < c.rxLen + count) newCap *= 2;
			var bigger = Bytes.alloc(newCap);
			if (c.rxLen > 0) bigger.blit(0, c.rxBuf, 0, c.rxLen);
			c.rxBuf = bigger;
		}
		c.rxBuf.blit(c.rxLen, src, 0, count);
		c.rxLen += count;
	}

	static function consumeRx(c:LanClient, count:Int)
	{
		c.rxHead += count;
		if (c.rxHead >= c.rxLen)
		{
			c.rxHead = 0;
			c.rxLen = 0;
			if (c.rxBuf.length > 262144)
				c.rxBuf = Bytes.alloc(16384);
		}
	}

	static function processClientRx(c:LanClient)
	{
		if (!c.upgraded)
		{
			compactRx(c);
			var hdrEnd = findHeaderEnd(c.rxBuf, c.rxLen);
			if (hdrEnd < 0)
			{
				if (c.rxLen > 16384) c.closed = true;
				return;
			}
			var hdrText = c.rxBuf.getString(0, hdrEnd);
			consumeRx(c, hdrEnd);

			var wsKey = '';
			for (line in hdrText.split('\r\n'))
			{
				var colon = line.indexOf(':');
				if (colon > 0)
				{
					var k = line.substr(0, colon).trim().toLowerCase();
					if (k == 'sec-websocket-key')
					{
						wsKey = line.substr(colon + 1).trim();
						break;
					}
				}
			}
			if (wsKey.length == 0)
			{
				var resp400 = 'HTTP/1.1 400 Bad Request\r\nConnection: close\r\n\r\n';
				queueRaw(c, Bytes.ofString(resp400));
				c.closed = true;
				return;
			}

			var acceptKey = Base64.encode(Sha1.make(Bytes.ofString(wsKey + WS_GUID)));
			var resp = 'HTTP/1.1 101 Switching Protocols\r\n'
				+ 'Upgrade: websocket\r\n'
				+ 'Connection: Upgrade\r\n'
				+ 'Sec-WebSocket-Accept: $acceptKey\r\n\r\n';
			queueRaw(c, Bytes.ofString(resp));
			c.upgraded = true;
		}

		while ((c.rxLen - c.rxHead) >= 2 && !c.closed)
		{
			var avail:Int = c.rxLen - c.rxHead;
			var b0 = c.rxBuf.get(c.rxHead);
			var b1 = c.rxBuf.get(c.rxHead + 1);
			var fin = (b0 & 0x80) != 0;
			var opcode:Int = b0 & 0x0F;
			var masked = (b1 & 0x80) != 0;
			var payloadLen:Int = b1 & 0x7F;
			var pos = 2;

			if (payloadLen == 126)
			{
				if (avail < 4) break;
				payloadLen = (c.rxBuf.get(c.rxHead + 2) << 8) | c.rxBuf.get(c.rxHead + 3);
				pos = 4;
			}
			else if (payloadLen == 127)
			{
				if (avail < 10) break;
				payloadLen = (c.rxBuf.get(c.rxHead + 6) << 24) | (c.rxBuf.get(c.rxHead + 7) << 16) | (c.rxBuf.get(c.rxHead + 8) << 8) | c.rxBuf.get(c.rxHead + 9);
				pos = 10;
			}

			if (payloadLen < 0 || payloadLen > 4 * 1024 * 1024)
			{
				c.closed = true;
				break;
			}

			var maskOff = c.rxHead + pos;
			if (masked) pos += 4;
			var totalLen = pos + payloadLen;
			if (avail < totalLen) break;

			var payload:Bytes = payloadLen > 0 ? c.rxBuf.sub(c.rxHead + pos, payloadLen) : Bytes.alloc(0);
			if (masked && payloadLen > 0)
			{
				var m0 = c.rxBuf.get(maskOff);
				var m1 = c.rxBuf.get(maskOff + 1);
				var m2 = c.rxBuf.get(maskOff + 2);
				var m3 = c.rxBuf.get(maskOff + 3);
				var i = 0;
				var end4:Int = payloadLen & ~3;
				while (i < end4)
				{
					payload.set(i, payload.get(i) ^ m0);
					payload.set(i + 1, payload.get(i + 1) ^ m1);
					payload.set(i + 2, payload.get(i + 2) ^ m2);
					payload.set(i + 3, payload.get(i + 3) ^ m3);
					i += 4;
				}
				while (i < payloadLen)
				{
					var mb = switch (i & 3)
					{
						case 0: m0;
						case 1: m1;
						case 2: m2;
						default: m3;
					};
					payload.set(i, payload.get(i) ^ mb);
					i++;
				}
			}
			consumeRx(c, totalLen);

			if (opcode == 0x08)
			{
				sendFrame(c, 0x08, Bytes.alloc(0));
				c.closed = true;
				break;
			}
			else if (opcode == 0x09) // ping
			{
				sendFrame(c, 0x0A, payload);
				continue;
			}
			else if (opcode == 0x0A) // pong
			{
				continue;
			}

			if (opcode != 0x00)
			{
				if (fin)
				{
					dispatchPayload(c, opcode, payload);
				}
				else
				{
					c.fragOpcode = opcode;
					c.fragBuf = new BytesBuffer();
					c.fragBuf.addBytes(payload, 0, payload.length);
				}
			}
			else if (c.fragBuf != null)
			{
				c.fragBuf.addBytes(payload, 0, payload.length);
				if (fin)
				{
					var combined = c.fragBuf.getBytes();
					var op = c.fragOpcode;
					c.fragBuf = null;
					c.fragOpcode = 0;
					dispatchPayload(c, op, combined);
				}
			}
		}
	}

	static function dispatchPayload(c:LanClient, opcode:Int, payload:Bytes)
	{
		if (opcode == 0x01)
		{
			try
			{
				var parsed:Dynamic = Json.parse(payload.toString());
				handleJsonMessage(c, parsed);
			}
			catch (_:Dynamic) {}
		}
		else if (opcode == 0x02)
		{
			handleBinaryMessage(c, payload);
		}
	}

	static function flushClientTx(c:LanClient)
	{
		while (c.txQueue.length > 0 && !c.closed)
		{
			var front = c.txQueue[0];
			var rem = front.length - c.txOffset;
			if (rem <= 0)
			{
				c.txQueue.shift();
				c.txOffset = 0;
				continue;
			}
			try
			{
				var n = c.sock.output.writeBytes(front, c.txOffset, rem);
				if (n <= 0) break;
				c.txOffset += n;
				c.txQueuedBytes = Std.int(Math.max(0, c.txQueuedBytes - n));
				if (c.txOffset >= front.length)
				{
					c.txQueue.shift();
					c.txOffset = 0;
				}
			}
			catch (err:Error)
			{
				switch (err)
				{
					case Blocked:
						break;
					default:
						c.closed = true;
						break;
				}
			}
			catch (_:Dynamic)
			{
				c.closed = true;
				break;
			}
		}
	}

	static function buildDiscoveryBeaconBytes():Bytes
	{
		var room:LanRoom = null;
		for (r in _rooms)
		{
			room = r;
			break;
		}
		if (room == null) return null;
		var host = room.members.get(room.hostId);
		var payload = Json.stringify({
			magic: LanDiscovery.BEACON_MAGIC,
			protocol: OnlineManager.PROTOCOL_VERSION,
			hostIp: LanDiscovery.getPrimaryLocalIp(false),
			port: boundPort,
			roomId: room.id,
			roomName: room.name,
			hostName: host != null ? host.name : 'Host',
			song: room.song.length > 0 ? room.song : 'No song selected',
			modFolder: room.modFolder,
			playerCount: getActivePlayers(room).length,
			maxPlayers: room.maxPlayers,
			inGame: room.inGame,
			hasPassword: room.password.length > 0,
			syncMode: room.syncMode,
			streamOptimized: room.streamOptimized,
			version: room.version
		});
		return Bytes.ofString(payload);
	}

	static function broadcastUdpBeacon(udp:UdpSocket, includeSlash24Sweep:Bool = false)
	{
		if (udp == null) return;
		var data = buildDiscoveryBeaconBytes();
		if (data == null) return;
		LanDiscovery.sendUdpMultiInterface(udp, data, LanDiscovery.DISCOVERY_PORT, true, includeSlash24Sweep);
	}

	static function runServerThread(preferredPort:Int)
	{
		var listener:Socket = null;
		var actualPort = -1;
		for (offset in 0...9)
		{
			var tryPort = preferredPort + offset;
			var s:Socket = null;
			try
			{
				s = new Socket();
				s.bind(new Host('0.0.0.0'), tryPort);
				s.listen(16);
				s.setBlocking(false);
				listener = s;
				actualPort = tryPort;
				break;
			}
			catch (_:Dynamic)
			{
				if (s != null) try { s.close(); } catch (_:Dynamic) {}
			}
		}

		if (listener == null || actualPort < 0)
		{
			_stateMutex.acquire();
			lastError = 'Could not bind local LAN TCP port ($preferredPort..${preferredPort + 8}).';
			_startOk = false;
			_startDone = true;
			_stateMutex.release();
			_startLock.release();
			return;
		}

		var udp:UdpSocket = null;
		// retry binding UDP discovery port 2568 (handles Windows non-SO_REUSEADDR release timing);
		// if another external process owns 2568, fall back to an ephemeral port so outbound beacons STILL work
		for (attempt in 0...8)
		{
			var u:UdpSocket = null;
			try
			{
				u = new UdpSocket();
				try { u.setBroadcast(true); } catch (_:Dynamic) {}
				u.bind(new Host('0.0.0.0'), LanDiscovery.DISCOVERY_PORT);
				u.setBlocking(false);
				udp = u;
				break;
			}
			catch (_:Dynamic)
			{
				if (u != null) try { u.close(); } catch (_:Dynamic) {}
				Sys.sleep(0.025);
			}
		}
		if (udp == null)
		{
			try
			{
				udp = new UdpSocket();
				try { udp.setBroadcast(true); } catch (_:Dynamic) {}
				udp.bind(new Host('0.0.0.0'), 0);
				udp.setBlocking(false);
			}
			catch (_:Dynamic)
			{
				if (udp != null) try { udp.close(); } catch (_:Dynamic) {}
				udp = null;
			}
		}

		_clients = new Map();
		_rooms = new Map();
		_transfers = new Map();
		boundPort = actualPort;
		isRunning = true;

		_stateMutex.acquire();
		_startOk = true;
		_startDone = true;
		_stateMutex.release();
		_startLock.release();

		var ioBuf = Bytes.alloc(131072);
		var udpBuf = Bytes.alloc(1024);
		var udpSender = new Address();
		var lastBeaconAt = 0.0;
		var lastBeaconSweepAt = 0.0;
		var lastSweepAt = Sys.time();

		while (true)
		{
			_stateMutex.acquire();
			var stopNow = _stopRequested;
			_stateMutex.release();
			if (stopNow) break;

			var readArr:Array<Socket> = [listener];
			if (udp != null) readArr.push(udp);
			var writeArr:Array<Socket> = [];
			var sockToClient:Map<Socket, LanClient> = new Map();

			for (c in _clients)
			{
				if (c.closed) continue;
				readArr.push(c.sock);
				if (c.txQueue.length > 0) writeArr.push(c.sock);
				sockToClient.set(c.sock, c);
			}

			var hasTransfers:Bool = _transfers.iterator().hasNext();
			var hasClients:Bool = (readArr.length > (udp != null ? 2 : 1));
			var timeout:Float = (writeArr.length > 0 || hasTransfers) ? 0.001 : (hasClients ? 0.008 : 0.025);
			var sel:{read:Array<Socket>, write:Array<Socket>, others:Array<Socket>} = null;
			try
			{
				sel = Socket.select(readArr, writeArr.length > 0 ? writeArr : null, null, timeout);
			}
			catch (_:Dynamic)
			{
				Sys.sleep(0.005);
			}

			var now = Sys.time();

			if (sel != null)
			{
				if (sel.write != null)
				{
					for (ws in sel.write)
					{
						var c = sockToClient.get(ws);
						if (c != null && !c.closed) flushClientTx(c);
					}
				}

				if (sel.read != null)
				{
					for (rs in sel.read)
					{
						if (rs == listener)
						{
							for (_ in 0...8)
							{
								try
								{
									var accepted = listener.accept();
									if (accepted == null) break;
									accepted.setBlocking(false);
									try { accepted.setFastSend(true); } catch (_:Dynamic) {}
									var cid = makeId(10);
									var nc:LanClient = {
										id: cid,
										sock: accepted,
										upgraded: false,
										rxBuf: Bytes.alloc(16384),
										rxHead: 0,
										rxLen: 0,
										fragOpcode: 0,
										fragBuf: null,
										txQueue: [],
										txOffset: 0,
										txQueuedBytes: 0,
										name: 'Player' + cid.substr(0, 4),
										platform: 'LAN',
										version: '',
										skin: '',
										allowCharSwap: true,
										voiceEnabled: false,
										roomId: '',
										lastActivityAt: now,
										lastPingSentAt: now,
										closed: false
									};
									_clients.set(cid, nc);
								}
								catch (err:Error)
								{
									break;
								}
								catch (_:Dynamic)
								{
									break;
								}
							}
						}
						else if (udp != null && rs == udp)
						{
							for (_ in 0...16)
							{
								try
								{
									var n = udp.readFrom(udpBuf, 0, udpBuf.length, udpSender);
									if (n <= 0) break;
									var txt = udpBuf.getString(0, n).trim();
									if (txt.startsWith(LanDiscovery.PROBE_MAGIC))
									{
										var beacon = buildDiscoveryBeaconBytes();
										if (beacon != null)
										{
											try { udp.sendTo(beacon, 0, beacon.length, udpSender); } catch (_:Dynamic) {}
											// also reply to client's well-known discovery port 2568 in case the probe came from a per-interface ephemeral socket
											if (udpSender.port != LanDiscovery.DISCOVERY_PORT)
											{
												var stdReply = udpSender.clone();
												stdReply.port = LanDiscovery.DISCOVERY_PORT;
												try { udp.sendTo(beacon, 0, beacon.length, stdReply); } catch (_:Dynamic) {}
											}
										}
									}
								}
								catch (err:Error)
								{
									break;
								}
								catch (_:Dynamic)
								{
									break;
								}
							}
						}
						else
						{
							var c = sockToClient.get(rs);
							if (c == null || c.closed) continue;
							var reads = 0;
							while (reads < 32 && !c.closed)
							{
								reads++;
								try
								{
									var n = c.sock.input.readBytes(ioBuf, 0, ioBuf.length);
									if (n <= 0)
									{
										c.closed = true;
										break;
									}
									c.lastActivityAt = now;
									appendRx(c, ioBuf, n);
									if (c.rxLen > 1024 * 1024) break;
								}
								catch (err:Error)
								{
									switch (err)
									{
										case Blocked:
											break;
										default:
											c.closed = true;
											break;
									}
								}
								catch (_:Eof)
								{
									c.closed = true;
									break;
								}
								catch (_:Dynamic)
								{
									c.closed = true;
									break;
								}
							}
							if (!c.closed && c.rxLen > 0)
								processClientRx(c);
							if (!c.closed && c.txQueue.length > 0)
								flushClientTx(c);
						}
					}
				}
			}

			// immediate flush for newly queued replies generated during handleJsonMessage
			for (c in _clients)
			{
				if (!c.closed && c.txQueue.length > 0)
					flushClientTx(c);
			}

			// periodic UDP LAN discovery beacon (plus immediate emit + /24 unicast sweep so PC hosts punch outbound
			// UDP firewall pinholes directly to Android phones on the same Wi-Fi)
			if (udp != null && (_forceImmediateBeacon || (now - lastBeaconAt) >= 1.0))
			{
				var doSweep = _forceImmediateBeacon || (now - lastBeaconSweepAt) >= 2.4;
				_forceImmediateBeacon = false;
				lastBeaconAt = now;
				if (doSweep) lastBeaconSweepAt = now;
				broadcastUdpBeacon(udp, doSweep);
			}

			// periodic match deadlines & dead-client cleanup
			if ((now - lastSweepAt) >= 0.25)
			{
				lastSweepAt = now;
				for (room in _rooms)
				{
					if (room.inGame && !room.matchStarted && room.readyDeadlineAt > 0.0 && now >= room.readyDeadlineAt)
					{
						room.matchStarted = true;
						room.readyDeadlineAt = 0.0;
						var nowTs:Float = nowEpochMs();
						for (cid in room.memberOrder)
						{
							var m = room.members.get(cid);
							var cl = _clients.get(cid);
							if (m == null || m.leftMatch || cl == null || cl.closed || !cl.upgraded) continue;
							sendJson(cl, {
								t: 'startSong',
								ts: nowTs,
								serverTs: nowTs,
								startAtServerMs: nowTs + 600,
								startDelayMs: 600,
								forced: true
							});
						}
					}
					if (room.inGame && room.endDeadlineAt > 0.0 && now >= room.endDeadlineAt)
					{
						finalizeMatch(room);
					}
				}

				var deadIds:Array<String> = [];
				for (cid => c in _clients)
				{
					if (c.closed)
					{
						deadIds.push(cid);
					}
					else if ((now - c.lastActivityAt) > 65.0)
					{
						c.closed = true;
						deadIds.push(cid);
					}
					else if (c.upgraded && (now - c.lastActivityAt) > 25.0 && (now - c.lastPingSentAt) > 20.0)
					{
						c.lastPingSentAt = now;
						sendFrame(c, 0x09, Bytes.alloc(0));
					}
				}
				for (cid in deadIds)
				{
					var dc = _clients.get(cid);
					if (dc != null)
					{
						try { dc.sock.close(); } catch (_:Dynamic) {}
						_clients.remove(cid);
						leaveRoom(dc, false);
					}
				}
			}
		}

		// clean teardown of all sockets (flush queued notices first)
		for (c in _clients)
		{
			try
			{
				if (c.txQueue.length > 0) flushClientTx(c);
				if (c.upgraded && !c.closed)
				{
					var cf = encodeServerFrame(0x08, Bytes.alloc(0));
					c.sock.output.writeBytes(cf, 0, cf.length);
				}
			}
			catch (_:Dynamic) {}
			try { c.sock.close(); } catch (_:Dynamic) {}
		}
		_clients = new Map();
		_rooms = new Map();
		_transfers = new Map();
		if (udp != null) try { udp.close(); } catch (_:Dynamic) {}
		try { listener.close(); } catch (_:Dynamic) {}
		isRunning = false;
		_stopLock.release();
	}
	#end
}
