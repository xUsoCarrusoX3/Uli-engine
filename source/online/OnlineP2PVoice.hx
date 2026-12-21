package online;

import haxe.io.Bytes;
#if sys
import sys.net.Address;
import sys.net.Host;
import sys.net.UdpSocket;
import sys.thread.Mutex;
import sys.thread.Thread;
#end

using StringTools;

#if sys
private typedef VoiceP2PPeer =
{
	var id:String;
	var candidates:Array<OnlineP2PTransfer.P2PEndpoint>;
	var addrs:Array<{addr:Address, kind:String}>;
	var pubAddrs:Array<Address>;
	var peerIsSym:Bool;
	var activeAddr:Address;
	var direct:Bool;
	var firstAddedAt:Float;
	var firstOfferAt:Float;
	var lastPunchAt:Float;
	var lastSprayAt:Float;
	var lastRxAt:Float;
	var lastVerifiedTxAt:Float;
	var lastPongSentAt:Float;
	var lastVoiceProbeAt:Float;
	var txPings:Int;
	var rxPongs:Int;
	var rxVoice:Int;
	var rttMs:Int;
	var repliedOffer:Bool;
	var lastOfferSentAt:Float;
	var fallbackReported:Bool;
	var directReported:Bool;
}
#end

class OnlineP2PVoice
{
	static inline final MAGIC_0:Int = 0x55; // 'U'
	static inline final MAGIC_1:Int = 0x4C; // 'L'
	static inline final MAGIC_2:Int = 0x49; // 'I'
	static inline final MAGIC_3:Int = 0x56; // 'V'

	static inline final PKT_PING:Int = 0x01;
	static inline final PKT_PONG:Int = 0x02;
	static inline final PKT_VOICE:Int = 0x03;

	static inline final PUNCH_BUDGET_SEC:Float = 7.5;
	static inline final KEEPALIVE_SEC:Float = 2.2;
	static inline final TX_VERIFIED_WINDOW_SEC:Float = 8.5;
	static inline final DIRECT_STALE_SEC:Float = 12.0;
	static inline final OFFER_RESEND_FAST_SEC:Float = 2.8;
	static inline final OFFER_RESEND_SLOW_SEC:Float = 15.0;
	static inline final MAX_INCOMING_QUEUE:Int = 32;

	#if sys
	static var _mutex:Mutex = new Mutex();
	static var _sock:UdpSocket = null;
	static var _running:Bool = false;

	public static inline function isRunning():Bool
		return _running;
	static var _sessionGen:Int = 0;
	static var _roomId:String = '';
	static var _myId:String = '';
	static var _localEndpoints:Array<OnlineP2PTransfer.P2PEndpoint> = [];
	static var _localReady:Bool = false;
	static var _localIsSym:Bool = false;
	static var _peers:Map<String, VoiceP2PPeer> = new Map();
	static var _incoming:Array<Bytes> = [];
	static var _lastOfferBroadcastAt:Float = 0.0;
	#end

	public static function isSupported():Bool
	{
		#if sys
		return true;
		#else
		return false;
		#end
	}

	public static function syncRoom(roomId:String, myId:String, peerIds:Array<String>)
	{
		#if sys
		if (roomId == null || roomId.length == 0 || myId == null || myId.length == 0)
		{
			stop();
			return;
		}
		var needRestart = false;
		var toOfferIds:Array<String> = [];
		var readyEps:Array<OnlineP2PTransfer.P2PEndpoint> = null;

		_mutex.acquire();
		if (!_running || _roomId != roomId || _myId != myId)
		{
			needRestart = true;
		}
		else
		{
			var keepMap:Map<String, Bool> = new Map();
			if (peerIds != null)
			{
				for (pid in peerIds)
				{
					if (pid == null || pid.length == 0 || pid == myId) continue;
					keepMap.set(pid, true);
					if (!_peers.exists(pid))
					{
						_peers.set(pid, makePeer(pid));
						if (_localReady && _localEndpoints.length > 0)
							toOfferIds.push(pid);
					}
				}
			}
			var removeIds:Array<String> = [];
			for (k in _peers.keys())
				if (!keepMap.exists(k)) removeIds.push(k);
			for (rk in removeIds) _peers.remove(rk);
			if (toOfferIds.length > 0 && _localReady)
				readyEps = OnlineP2PTransfer.prioritizeOfferEndpoints(_localEndpoints);
		}
		_mutex.release();

		if (needRestart)
		{
			startForRoom(roomId, myId, peerIds);
		}
		else if (readyEps != null && readyEps.length > 0)
		{
			for (pid in toOfferIds)
				OnlineManager.sendVoiceOffer(pid, readyEps);
		}
		#end
	}

	public static function onPeerOffer(fromId:String, endpoints:Array<OnlineP2PTransfer.P2PEndpoint>)
	{
		#if sys
		if (fromId == null || fromId.length == 0 || endpoints == null || endpoints.length == 0) return;
		var replyEps:Array<OnlineP2PTransfer.P2PEndpoint> = null;
		var pingPkt:Bytes = null;
		var newAddrs:Array<Address> = [];
		var sockRef:UdpSocket = null;

		_mutex.acquire();
		if (!_running || fromId == _myId)
		{
			_mutex.release();
			return;
		}
		var peer = _peers.get(fromId);
		if (peer == null)
		{
			peer = makePeer(fromId);
			_peers.set(fromId, peer);
		}
		var seenAddr:Map<String, Bool> = new Map();
		for (existing in peer.addrs)
			seenAddr.set('${existing.addr.host}:${existing.addr.port}', true);

		var seenCand:Map<String, Bool> = new Map();
		for (ec in peer.candidates)
			if (ec != null && ec.ip != null) seenCand.set('${ec.ip}:${ec.port}:${ec.kind}', true);

		var seenPub:Map<String, Bool> = new Map();
		for (ep in peer.pubAddrs)
			seenPub.set('${ep.host}:${ep.port}', true);

		for (ep in endpoints)
		{
			if (ep == null || ep.ip == null || ep.port <= 0 || ep.port > 65535) continue;
			var ck = '${ep.ip}:${ep.port}:${ep.kind}';
			if (!seenCand.exists(ck))
			{
				seenCand.set(ck, true);
				peer.candidates.push(ep);
			}
			try
			{
				var ipInt:Int = new Host(ep.ip).ip;
				if (ipInt == 0) continue;
				if (ep.kind != 'lan')
				{
					if (peer.firstOfferAt <= 0.0) peer.firstOfferAt = Sys.time();
					if (ep.kind == 'sym') peer.peerIsSym = true;
					var pk = '$ipInt:${ep.port}';
					if (!seenPub.exists(pk))
					{
						seenPub.set(pk, true);
						var pa = new Address();
						pa.host = ipInt;
						pa.port = ep.port;
						peer.pubAddrs.push(pa);
					}
				}
				var portsToTry:Array<Int> = [ep.port];
				if (ep.kind == 'sym')
				{
					for (delta in [-16, -12, -8, -6, -4, -3, -2, -1, 1, 2, 3, 4, 5, 6, 8, 10, 12, 16, 20, 24, 32, 48, 64])
					{
						var p = ep.port + delta;
						if (p > 0 && p <= 65535) portsToTry.push(p);
					}
				}
				else if (ep.kind == 'stun')
				{
					// port-restricted home routers / cGNATs sometimes increment external UDP port by +1..+6 right after STUN
					for (delta in [-2, -1, 1, 2, 3, 4, 5, 6])
					{
						var p = ep.port + delta;
						if (p > 0 && p <= 65535) portsToTry.push(p);
					}
				}
				for (p in portsToTry)
				{
					var k = '$ipInt:$p';
					if (seenAddr.exists(k)) continue;
					seenAddr.set(k, true);
					var a = new Address();
					a.host = ipInt;
					a.port = p;
					peer.addrs.push({addr: a, kind: ep.kind});
					newAddrs.push(a);
				}
			}
			catch (_:Dynamic) {}
		}
		// extrapolate sequential NAT port stride across symmetric endpoints (helps carrier CGNATs)
		if (peer.pubAddrs.length >= 2)
		{
			var pLast = peer.pubAddrs[peer.pubAddrs.length - 1];
			var pPrev = peer.pubAddrs[peer.pubAddrs.length - 2];
			if (pLast.host == pPrev.host)
			{
				var stride:Int = pLast.port - pPrev.port;
				if (stride != 0 && stride >= -64 && stride <= 64)
				{
					for (step in 1...6)
					{
						var sp = pLast.port + stride * step;
						var sk = '${pLast.host}:$sp';
						if (sp > 1024 && sp <= 65535 && !seenAddr.exists(sk))
						{
							seenAddr.set(sk, true);
							var sa = new Address();
							sa.host = pLast.host;
							sa.port = sp;
							peer.addrs.push({addr: sa, kind: 'sym'});
							newAddrs.push(sa);
						}
					}
				}
			}
		}

		if (!peer.repliedOffer && _localReady && _localEndpoints.length > 0)
		{
			peer.repliedOffer = true;
			peer.lastOfferSentAt = Sys.time();
			replyEps = OnlineP2PTransfer.prioritizeOfferEndpoints(_localEndpoints);
		}
		if (newAddrs.length > 0 && _sock != null)
		{
			sockRef = _sock;
			pingPkt = buildControlPacket(PKT_PING, _myId, 0, true);
			stampControlPacketTs(pingPkt);
			peer.txPings++;
			peer.lastPunchAt = Sys.time();
		}
		_mutex.release();

		if (replyEps != null)
			OnlineManager.sendVoiceOffer(fromId, replyEps);

		if (sockRef != null && pingPkt != null)
		{
			for (a in newAddrs)
			{
				try { sockRef.sendTo(pingPkt, 0, pingPkt.length, a); } catch (_:Dynamic) {}
			}
		}
		#end
	}

	public static function sendVoiceFrame(myId:String, seq:Int, lvlByte:Int, adpcm16k:Bytes):Array<String>
	{
		var fallbackIds:Array<String> = [];
		#if sys
		if (myId == null || myId.length == 0 || adpcm16k == null) return fallbackIds;
		var directAddrs:Array<Address> = [];
		var sockRef:UdpSocket = null;
		var now = Sys.time();

		_mutex.acquire();
		if (_running && _sock != null)
		{
			sockRef = _sock;
			for (pid => p in _peers)
			{
				if (p == null) continue;
				// require bidirectional TX verification (recent PKT_PONG / reverse ACK) before suppressing WS fallback
				// prevents silent audio when asymmetric NAT or Windows firewall blocks a peer's inbound UDP while allowing outbound pings
				var txVerified:Bool = (p.direct && p.activeAddr != null && p.lastVerifiedTxAt > 0.0 && (now - p.lastVerifiedTxAt) <= TX_VERIFIED_WINDOW_SEC);
				if (txVerified)
				{
					directAddrs.push(p.activeAddr);
				}
				else
				{
					fallbackIds.push(pid);
					if (p.activeAddr != null && (now - p.lastVoiceProbeAt) >= 0.40)
					{
						p.lastVoiceProbeAt = now;
						directAddrs.push(p.activeAddr);
					}
				}
			}
		}
		_mutex.release();

		if (sockRef != null && directAddrs.length > 0)
		{
			var idBytes = Bytes.ofString(myId);
			if (idBytes.length > 0 && idBytes.length <= 48)
			{
				var pkt = Bytes.alloc(6 + idBytes.length + 3 + adpcm16k.length);
				pkt.set(0, MAGIC_0);
				pkt.set(1, MAGIC_1);
				pkt.set(2, MAGIC_2);
				pkt.set(3, MAGIC_3);
				pkt.set(4, PKT_VOICE);
				pkt.set(5, idBytes.length);
				pkt.blit(6, idBytes, 0, idBytes.length);
				var off:Int = 6 + idBytes.length;
				pkt.set(off, seq & 0xFF);
				pkt.set(off + 1, (seq >> 8) & 0xFF);
				pkt.set(off + 2, lvlByte & 0xFF);
				pkt.blit(off + 3, adpcm16k, 0, adpcm16k.length);

				for (addr in directAddrs)
				{
					try { sockRef.sendTo(pkt, 0, pkt.length, addr); } catch (_:Dynamic) {}
				}
			}
		}
		#end
		return fallbackIds;
	}

	public static function drainIncomingFrames(out:Array<Bytes>)
	{
		#if sys
		if (out == null) return;
		_mutex.acquire();
		if (_incoming.length > 0)
		{
			for (b in _incoming) out.push(b);
			_incoming = [];
		}
		_mutex.release();
		#end
	}

	public static function getDirectPeerCount():Int
	{
		#if sys
		var cnt = 0;
		var now = Sys.time();
		_mutex.acquire();
		for (_ => p in _peers)
			if (p != null && p.direct && p.lastVerifiedTxAt > 0.0 && (now - p.lastVerifiedTxAt) <= TX_VERIFIED_WINDOW_SEC) cnt++;
		_mutex.release();
		return cnt;
		#else
		return 0;
		#end
	}

	public static function getTotalPeerCount():Int
	{
		#if sys
		var cnt = 0;
		_mutex.acquire();
		for (_ => p in _peers)
			if (p != null) cnt++;
		_mutex.release();
		return cnt;
		#else
		return 0;
		#end
	}

	public static function getPeerRttMs(peerId:String):Int
	{
		#if sys
		if (peerId == null || peerId.length == 0 || !_running) return -1;
		var out = -1;
		var now = Sys.time();
		_mutex.acquire();
		var p = _peers.get(peerId);
		if (p != null && p.direct && p.rttMs > 0 && p.lastRxAt > 0.0 && (now - p.lastRxAt) <= DIRECT_STALE_SEC)
			out = p.rttMs;
		_mutex.release();
		return out;
		#else
		return -1;
		#end
	}

	public static function stop()
	{
		#if sys
		if (!_running && _sock == null) return;
		_mutex.acquire();
		_sessionGen++;
		_running = false;
		_roomId = '';
		_myId = '';
		_localReady = false;
		_localIsSym = false;
		_localEndpoints = [];
		_peers.clear();
		_incoming = [];
		// do not call _sock.close from the main thread while the worker thread is in readFrom/STUN
		// closing concurrently causes native SIGSEGV on Android. the worker closes its local sock on exit
		_sock = null;
		_mutex.release();
		#end
	}

	#if sys
	static function makePeer(id:String):VoiceP2PPeer
	{
		return {
			id: id,
			candidates: [],
			addrs: [],
			pubAddrs: [],
			peerIsSym: false,
			activeAddr: null,
			direct: false,
			firstAddedAt: Sys.time(),
			firstOfferAt: 0.0,
			lastPunchAt: 0.0,
			lastSprayAt: 0.0,
			lastRxAt: 0.0,
			lastVerifiedTxAt: 0.0,
			lastPongSentAt: 0.0,
			lastVoiceProbeAt: 0.0,
			txPings: 0,
			rxPongs: 0,
			rxVoice: 0,
			rttMs: -1,
			repliedOffer: false,
			lastOfferSentAt: 0.0,
			fallbackReported: false,
			directReported: false
		};
	}

	static function buildControlPacket(pktType:Int, myId:String, flags:Int = 0, withTs:Bool = false):Bytes
	{
		var idBytes = Bytes.ofString(myId);
		var idLen = Std.int(Math.min(48, idBytes.length));
		var pkt = Bytes.alloc(7 + idLen + (withTs ? 4 : 0));
		pkt.set(0, MAGIC_0);
		pkt.set(1, MAGIC_1);
		pkt.set(2, MAGIC_2);
		pkt.set(3, MAGIC_3);
		pkt.set(4, pktType & 0xFF);
		pkt.set(5, idLen);
		if (idLen > 0) pkt.blit(6, idBytes, 0, idLen);
		pkt.set(6 + idLen, flags & 0xFF);
		return pkt;
	}

	static inline function writeU32BE(b:Bytes, pos:Int, val:Int)
	{
		b.set(pos, (val >>> 24) & 0xFF);
		b.set(pos + 1, (val >>> 16) & 0xFF);
		b.set(pos + 2, (val >>> 8) & 0xFF);
		b.set(pos + 3, val & 0xFF);
	}

	static inline function readU32BE(b:Bytes, pos:Int):Int
	{
		return (b.get(pos) << 24) | (b.get(pos + 1) << 16) | (b.get(pos + 2) << 8) | b.get(pos + 3);
	}

	static inline function stampControlPacketTs(pkt:Bytes, ?nowSec:Float)
	{
		if (pkt != null && pkt.length >= 11)
		{
			var t:Float = (nowSec != null) ? nowSec : Sys.time();
			var ticks:Int = Std.int(Math.floor(t * 1000.0)) & 0x7FFFFFFF;
			writeU32BE(pkt, pkt.length - 4, ticks);
		}
	}

	static function summarizeEndpoints(eps:Array<OnlineP2PTransfer.P2PEndpoint>):String
	{
		if (eps == null || eps.length == 0) return '0';
		var kinds:Array<String> = [];
		for (ep in eps)
			if (ep != null && !kinds.contains(ep.kind)) kinds.push(ep.kind);
		return '${eps.length}(${kinds.join("+")})';
	}

	static function startForRoom(roomId:String, myId:String, peerIds:Array<String>)
	{
		stop();
		var sock:UdpSocket = null;
		var boundPort = 0;
		try
		{
			sock = new UdpSocket();
			sock.bind(new Host('0.0.0.0'), 0);
			sock.setBlocking(false);
			boundPort = sock.host().port;
			OnlineP2PTransfer.configureLargeUdpBuffers(sock, 262144);
		}
		catch (e:Dynamic)
		{
			trace('[OnlineP2PVoice] UDP bind failed: $e');
			try { if (sock != null) sock.close(); } catch (_:Dynamic) {}
			return;
		}

		var myGen = 0;
		_mutex.acquire();
		myGen = ++_sessionGen;
		_sock = sock;
		_running = true;
		_roomId = roomId;
		_myId = myId;
		_localReady = false;
		_localEndpoints = [];
		_peers.clear();
		_incoming = [];
		if (peerIds != null)
		{
			for (pid in peerIds)
				if (pid != null && pid.length > 0 && pid != myId) _peers.set(pid, makePeer(pid));
		}
		_mutex.release();

		// discover LAN + STUN endpoints and run UDP voice loop in one dedicated thread
		Thread.create(function()
		{
			var eps:Array<OnlineP2PTransfer.P2PEndpoint> = [];
			var seen:Map<String, Bool> = new Map();
			var primaryLanIp:String = null;
			try
			{
				for (iface in LanDiscovery.getLocalInterfaces())
				{
					if (iface == null || iface.ip == null || iface.ip.length == 0) continue;
					if (primaryLanIp == null) primaryLanIp = iface.ip;
					var k = '${iface.ip}:$boundPort';
					if (!seen.exists(k))
					{
						seen.set(k, true);
						eps.push({ip: iface.ip, port: boundPort, kind: 'lan'});
					}
				}
			}
			catch (_:Dynamic) {}

			var isSym = false;
			var publicIp:String = null;
			var upnpMapped = false;
			if (!OnlineManager.isLanMode)
			{
				// run UPnP-IGD asynchronously in background
				if (primaryLanIp != null)
				{
					var uLanIp = primaryLanIp;
					var uPort = boundPort;
					Thread.create(function()
					{
						try
						{
							if (OnlineP2PTransfer.tryUpnpMapUdpPort(uLanIp, uPort))
							{
								_mutex.acquire();
								if (_running && _sessionGen == myGen) upnpMapped = true;
								_mutex.release();
							}
						}
						catch (_:Dynamic) {}
					});
				}
				try
				{
					var stunRes = OnlineP2PTransfer.discoverStunEndpoints(sock, 1.65);
					isSym = stunRes.isSymmetric;
					for (ep in stunRes.endpoints)
					{
						if (publicIp == null && ep.ip != null && ep.ip.length > 0)
							publicIp = ep.ip;
						var k = '${ep.ip}:${ep.port}';
						if (!seen.exists(k))
						{
							seen.set(k, true);
							eps.push(ep);
						}
					}
				}
				catch (_:Dynamic) {}
			}

			var shouldBroadcast = false;
			_mutex.acquire();
			if (_running && _sessionGen == myGen)
			{
				_localEndpoints = eps;
				_localReady = true;
				_localIsSym = isSym;
				_lastOfferBroadcastAt = Sys.time();
				shouldBroadcast = eps.length > 0;
			}
			_mutex.release();

			if (shouldBroadcast)
			{
				var pubFirstEps = OnlineP2PTransfer.prioritizeOfferEndpoints(eps);
				P2PDebugLog.info('VOICE', 'offer_init count=${pubFirstEps.length} sym=$isSym');
				OnlineManager.runOnMain(function()
				{
					OnlineManager.sendVoiceOffer(null, pubFirstEps);
				});
			}

			var recvBuf = Bytes.alloc(512);
			var fromAddr = new Address();
			var pingPkt = buildControlPacket(PKT_PING, myId, 0, true);
			var pingAckPkt = buildControlPacket(PKT_PING, myId, 1, true);
			var pongPkt = buildControlPacket(PKT_PONG, myId, 1, false);
			var pongTsPkt = buildControlPacket(PKT_PONG, myId, 1, true);
			var myTsOff:Int = pongTsPkt.length - 4;
			var lateStunTxIds:Array<Bytes> = [];
			var lastStunRefreshAt = Sys.time();
			var hasPublicEp:Bool = (publicIp != null && publicIp.length > 0);

			try
			{
			while (true)
			{
				_mutex.acquire();
				var alive = (_running && _sessionGen == myGen && _sock == sock);
				var hasPeersNow:Bool = _peers.keys().hasNext();
				_mutex.release();
				if (!alive) break;

				var gotAny = false;
				var safety = 0;
				while (safety++ < 64)
				{
					var n = 0;
					try { n = sock.readFrom(recvBuf, 0, recvBuf.length, fromAddr); }
					catch (_:Dynamic) { break; }
					if (n < 7) continue;
					gotAny = true;

					if (n >= 20 && lateStunTxIds.length > 0 && recvBuf.get(0) == 0x01 && recvBuf.get(1) == 0x01)
					{
						var matchedStun = false;
						for (txId in lateStunTxIds)
						{
							var parsedStun = OnlineP2PTransfer.parseStunResponse(recvBuf, n, txId);
							if (parsedStun != null)
							{
								matchedStun = true;
								if (publicIp == null || publicIp.length == 0) publicIp = parsedStun.ip;
								hasPublicEp = true;
								var sk = '${parsedStun.ip}:${parsedStun.port}';
								if (!seen.exists(sk))
								{
									seen.set(sk, true);
									eps.push(parsedStun);
									var updatedEps:Array<OnlineP2PTransfer.P2PEndpoint> = null;
									_mutex.acquire();
									if (_running && _sessionGen == myGen)
									{
										_localEndpoints = eps.copy();
										_localReady = true;
										updatedEps = OnlineP2PTransfer.prioritizeOfferEndpoints(_localEndpoints);
									}
									_mutex.release();
									if (updatedEps != null)
									{
										OnlineManager.runOnMain(function()
										{
											OnlineManager.sendVoiceOffer(null, updatedEps);
										});
									}
								}
								break;
							}
						}
						if (matchedStun) continue;
					}

					if (recvBuf.get(0) != MAGIC_0 || recvBuf.get(1) != MAGIC_1 || recvBuf.get(2) != MAGIC_2 || recvBuf.get(3) != MAGIC_3)
						continue;

					var pType:Int = recvBuf.get(4);
					var idLen:Int = recvBuf.get(5);
					if (idLen <= 0 || idLen > 48 || 6 + idLen > n) continue;
					var senderId:String = recvBuf.getString(6, idLen);
					if (senderId == null || senderId.length == 0 || senderId == myId) continue;

					var now = Sys.time();
					var replyPong = false;
					var replyPongHasTs = false;
					var replyPingAck = false;
					var voiceOut:Bytes = null;
					var ctrlFlags:Int = (pType != PKT_VOICE && n >= 7 + idLen) ? recvBuf.get(6 + idLen) : 0;
					var hasPingTs = (pType == PKT_PING && n >= 11 + idLen);
					if (hasPingTs)
					{
						pongTsPkt.blit(myTsOff, recvBuf, 7 + idLen, 4);
						replyPongHasTs = true;
					}
					var pongEchoDiffMs = -1;
					if (pType == PKT_PONG && n >= 11 + idLen)
					{
						var sentTicks:Int = readU32BE(recvBuf, 7 + idLen);
						var nowTicks:Int = Std.int(Math.floor(now * 1000.0)) & 0x7FFFFFFF;
						var diff:Int = nowTicks - sentTicks;
						if (diff >= 1 && diff < 5000) pongEchoDiffMs = diff;
					}

					if (pType == PKT_VOICE)
					{
						var payloadOff:Int = 6 + idLen;
						var payloadLen:Int = n - payloadOff;
						if (payloadLen >= 3 + 84 && payloadLen <= 3 + 170)
						{
							voiceOut = Bytes.alloc(2 + idLen + payloadLen);
							voiceOut.set(0, OnlineVoiceChat.VOICE_BINARY_OPCODE);
							voiceOut.set(1, idLen);
							voiceOut.blit(2, recvBuf, 6, idLen);
							voiceOut.blit(2 + idLen, recvBuf, payloadOff, payloadLen);
						}
					}

					var clonedAddr = new Address();
					clonedAddr.host = fromAddr.host;
					clonedAddr.port = fromAddr.port;

					_mutex.acquire();
					var peer = _peers.get(senderId);
					if (peer == null)
					{
						// ignore unsolicited UDP packets from unknown senders not in our authenticated room roster
						_mutex.release();
						continue;
					}
					var wasDirect:Bool = peer.direct;
					peer.activeAddr = clonedAddr;
					peer.lastRxAt = now;
					peer.direct = true;
					if ((ctrlFlags & 1) != 0)
						peer.lastVerifiedTxAt = now;
					if (pType == PKT_PING)
					{
						replyPong = true;
						peer.lastPongSentAt = now;
						if (peer.lastVerifiedTxAt <= 0.0 || (now - peer.lastVerifiedTxAt) > 3.2)
							replyPingAck = true;
					}
					else if (pType == PKT_PONG)
					{
						peer.rxPongs++;
						peer.lastVerifiedTxAt = now;
						if (pongEchoDiffMs > 0)
							peer.rttMs = (peer.rttMs <= 0) ? pongEchoDiffMs : Std.int(Math.max(1, Math.round(peer.rttMs * 0.6 + pongEchoDiffMs * 0.4)));
					}
					else if (pType == PKT_VOICE && voiceOut != null)
					{
						peer.rxVoice++;
						if (!wasDirect || peer.rxPongs == 0 || (now - peer.lastPongSentAt) >= 1.5)
						{
							replyPong = true; // confirm reverse UDP NAT path continuously so peer keeps TX verified in 1 RTT
							peer.lastPongSentAt = now;
						}
						while (_incoming.length >= MAX_INCOMING_QUEUE) _incoming.shift();
						_incoming.push(voiceOut);
					}
					_mutex.release();

					if (replyPong)
					{
						var txPong = replyPongHasTs ? pongTsPkt : pongPkt;
						try { sock.sendTo(txPong, 0, txPong.length, clonedAddr); } catch (_:Dynamic) {}
						if (!wasDirect)
							try { sock.sendTo(txPong, 0, txPong.length, clonedAddr); } catch (_:Dynamic) {}
					}
					if (replyPingAck)
					{
						stampControlPacketTs(pingAckPkt, now);
						try { sock.sendTo(pingAckPkt, 0, pingAckPkt.length, clonedAddr); } catch (_:Dynamic) {}
					}
				}

				// if async UPnP finished after STUN, immediately advertise the mapped external port too
				var lateUpnpEps:Array<OnlineP2PTransfer.P2PEndpoint> = null;
				if (upnpMapped && publicIp != null)
				{
					var uk = '$publicIp:$boundPort';
					if (!seen.exists(uk))
					{
						seen.set(uk, true);
						eps.unshift({ip: publicIp, port: boundPort, kind: 'upnp'});
						_mutex.acquire();
						if (_running && _sessionGen == myGen)
						{
							_localEndpoints = eps.copy();
							lateUpnpEps = OnlineP2PTransfer.prioritizeOfferEndpoints(_localEndpoints);
						}
						_mutex.release();
					}
				}
				if (lateUpnpEps != null)
				{
					OnlineManager.runOnMain(function()
					{
						OnlineManager.sendVoiceOffer(null, lateUpnpEps);
					});
				}

				// periodic hole-punch, progressive port-spray, keepalive, offer re-sync & automatic failure diagnostics
				var now = Sys.time();
				if (!OnlineManager.isLanMode)
				{
					var stunRefreshPeriod:Float = hasPublicEp ? 18.0 : 2.5;
					if ((now - lastStunRefreshAt) >= stunRefreshPeriod)
					{
						lastStunRefreshAt = now;
						var needStun = !hasPublicEp;
						if (!needStun)
						{
							_mutex.acquire();
							for (_ => p in _peers)
								if (p != null && !p.direct) { needStun = true; break; }
							_mutex.release();
						}
						if (needStun)
						{
							if (lateStunTxIds.length > 24) lateStunTxIds = [];
							OnlineP2PTransfer.sendStunProbes(sock, lateStunTxIds);
						}
					}
				}
				var punchesToSend:Array<Address> = [];
				var sprayTargets:Array<{addr:Address, isSym:Bool}> = [];
				var offersToResend:Array<String> = [];
				var epsForResend:Array<OnlineP2PTransfer.P2PEndpoint> = null;
				var autoReports:Array<{summary:String, details:String, reason:String, peer:String}> = [];
				var directAudits:Array<{peer:String, ms:Int, recovered:Bool, diag:String}> = [];

				_mutex.acquire();
				var localSum = summarizeEndpoints(_localEndpoints);
				var symFlag = _localIsSym;
				var rIdSnap = _roomId;
				var hasEps = (_localReady && _localEndpoints.length > 0);
				for (pid => p in _peers)
				{
					if (p == null) continue;
					var punchClockStart:Float = (p.firstOfferAt > 0.0) ? p.firstOfferAt : p.firstAddedAt;
					if (p.direct)
					{
						if (p.lastRxAt > 0.0 && (now - p.lastRxAt) > DIRECT_STALE_SEC)
						{
							p.direct = false;
							p.rttMs = -1;
							p.lastVerifiedTxAt = 0.0;
							p.lastPunchAt = 0.0;
						}
						else
						{
							if ((now - p.lastPunchAt) >= KEEPALIVE_SEC && p.activeAddr != null)
							{
								p.lastPunchAt = now;
								p.txPings++;
								punchesToSend.push(p.activeAddr);
							}
							if (!p.directReported && p.lastVerifiedTxAt > 0.0)
							{
								p.directReported = true;
								var peerSumOk = summarizeEndpoints(p.candidates);
								var cMs = Std.int(Math.max(0, Math.round((now - punchClockStart) * 1000)));
								directAudits.push({
									peer: pid,
									ms: cMs,
									recovered: p.fallbackReported,
									diag: '$localSum(sym=$symFlag) vs $peerSumOk'
								});
							}
							var dAge:Float = now - punchClockStart;
							if (!p.fallbackReported && dAge >= PUNCH_BUDGET_SEC && p.txPings >= 4 && p.lastVerifiedTxAt <= 0.0)
							{
								p.fallbackReported = true;
								var peerSumA = summarizeEndpoints(p.candidates);
								var diagA = 'kind=voice_p2p | err=one_way_udp_asymmetric | room=$rIdSnap | lan=${OnlineManager.isLanMode} | local=$localSum(sym=$symFlag) | peer=$peerSumA | tx=${p.txPings} | rxPongs=${p.rxPongs} | fallback=ws_8khz_kept';
								autoReports.push({
									summary: 'Voice P2P asymmetric UDP (inbound ok, remote RX blocked) -> WS fallback active ($localSum vs $peerSumA)',
									details: diagA,
									reason: 'one_way_udp_asymmetric',
									peer: pid
								});
							}
						}
					}
					else
					{
						var age:Float = now - punchClockStart;
						var offerInterval:Float = (age <= 15.0) ? OFFER_RESEND_FAST_SEC : OFFER_RESEND_SLOW_SEC;
						if (hasEps && (now - p.lastOfferSentAt) >= offerInterval)
						{
							p.lastOfferSentAt = now;
							offersToResend.push(pid);
							if (epsForResend == null)
								epsForResend = OnlineP2PTransfer.prioritizeOfferEndpoints(_localEndpoints);
						}
						if (p.addrs.length > 0)
						{
							// mirror OnlineP2PTransfer's fast 50ms simultaneous punch burst for the first 5.5s after peer endpoints arrive
							var interval:Float = (age <= PUNCH_BUDGET_SEC) ? 0.050 : 3.5;
							if ((now - p.lastPunchAt) >= interval)
							{
								p.lastPunchAt = now;
								p.txPings++;
								for (item in p.addrs)
									punchesToSend.push(item.addr);
							}
							// progressive port-prediction spray (6..+28 / -12..+48 for symmetric NAT) matching OnlineP2PTransfer
							var sprayDelay:Float = p.peerIsSym ? 0.35 : 0.85;
							var sprayPeriod:Float = p.peerIsSym ? 0.24 : 0.30;
							if (!OnlineManager.isLanMode && p.pubAddrs.length > 0 && age >= sprayDelay && age <= (PUNCH_BUDGET_SEC + 1.5) && (now - p.lastSprayAt) >= sprayPeriod)
							{
								p.lastSprayAt = now;
								for (pa in p.pubAddrs)
									sprayTargets.push({addr: pa, isSym: p.peerIsSym});
							}
							if (!p.fallbackReported && p.firstOfferAt > 0.0 && age >= PUNCH_BUDGET_SEC && p.txPings >= 10 && p.rxPongs == 0 && p.rxVoice == 0)
							{
								p.fallbackReported = true;
								var peerSum = summarizeEndpoints(p.candidates);
								var diag = 'kind=voice_p2p | err=no_udp_reply | room=$rIdSnap | lan=${OnlineManager.isLanMode} | local=$localSum(sym=$symFlag) | peer=$peerSum | tx=${p.txPings} | rx=0 | fallback=render_8khz_ws';
								autoReports.push({
									summary: 'Voice P2P no_udp_reply -> 8kHz WS fallback ($localSum vs $peerSum)',
									details: diag,
									reason: 'no_udp_reply',
									peer: pid
								});
							}
						}
					}
				}
				_mutex.release();

				if (offersToResend.length > 0 && epsForResend != null)
				{
					OnlineManager.runOnMain(function()
					{
						if (offersToResend.length >= 2)
							OnlineManager.sendVoiceOffer(null, epsForResend);
						else
							OnlineManager.sendVoiceOffer(offersToResend[0], epsForResend);
					});
				}

				if (punchesToSend.length > 0 || sprayTargets.length > 0)
					stampControlPacketTs(pingPkt, now);

				for (addr in punchesToSend)
				{
					try { sock.sendTo(pingPkt, 0, pingPkt.length, addr); } catch (_:Dynamic) {}
				}
				if (sprayTargets.length > 0)
				{
					var sprayAddr = new Address();
					for (st in sprayTargets)
					{
						var loD:Int = st.isSym ? -12 : -6;
						var hiD:Int = st.isSym ? 48 : 28;
						sprayAddr.host = st.addr.host;
						var baseP:Int = st.addr.port;
						for (delta in loD...hiD)
						{
							if (delta == 0) continue;
							var tp:Int = baseP + delta;
							if (tp > 1024 && tp <= 65535)
							{
								sprayAddr.port = tp;
								try { sock.sendTo(pingPkt, 0, pingPkt.length, sprayAddr); } catch (_:Dynamic) {}
							}
						}
					}
				}

				if (directAudits.length > 0)
				{
					for (da in directAudits)
					{
						OnlineManager.runOnMain(function()
						{
							OnlineModSync.addTransferLog('[Voice P2P] Directo OK (${da.peer} en ${da.ms}ms${da.recovered ? " [RECUPERADO]" : ""} | ${da.diag})');
							OnlineManager.recordNetMetric(da.recovered ? 'voice_p2p_recovered' : 'voice_p2p_ok', {
								room: rIdSnap,
								peer: da.peer,
								sec: da.ms / 1000.0,
								diag: da.diag
							});
						});
					}
				}

				if (autoReports.length > 0)
				{
					for (rep in autoReports)
					{
						OnlineManager.runOnMain(function()
						{
							OnlineModSync.addTransferLog('[Voice P2P] ${rep.summary}', true);
							OnlineManager.recordNetMetric('voice_ws_fallback', {
								room: rIdSnap,
								peer: rep.peer,
								reason: rep.reason,
								diag: rep.details
							});
							OnlineManager.recordTransferDiag('voice', rep.summary, rep.details);
						});
					}
				}

				if (!gotAny) Sys.sleep(hasPeersNow ? 0.010 : 0.030);
			}
			}
			catch (_:Dynamic) {}
			// always release the UDP file descriptor on worker exit to prevent Android FD exhaustion
			try { sock.close(); } catch (_:Dynamic) {}
		});
	}
	#end
}
