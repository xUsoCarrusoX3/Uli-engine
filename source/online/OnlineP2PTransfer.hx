package online;

import haxe.crypto.Crc32;
import haxe.io.Bytes;
import haxe.io.BytesBuffer;
#if sys
import sys.net.Address;
import sys.net.Host;
import sys.net.UdpSocket;
import sys.thread.Mutex;
import sys.thread.Thread;
#end

using StringTools;

typedef P2PEndpoint =
{
	var ip:String;
	var port:Int;
	var kind:String; // 'lan' | 'stun' | 'upnp' | 'sym'
}

#if sys
private typedef UnackedSegment =
{
	var seq:Int;
	var pkt:Bytes;
	var sentAt:Float;
	var retries:Int;
	var dupAcks:Int;
}
#end

#if cpp
@:cppFileCode('
#ifdef HX_WINDOWS
#include <winsock2.h>
#include <windows.h>
typedef SOCKET ULI_SOCKET;
typedef unsigned int (__stdcall *ULI_TIMEP_FN)(unsigned int);
static void uli_win_timer_period(bool enable) {
	static HMODULE hWinmm = NULL;
	static ULI_TIMEP_FN pBegin = NULL;
	static ULI_TIMEP_FN pEnd = NULL;
	if (!hWinmm) {
		hWinmm = LoadLibraryA("winmm.dll");
		if (hWinmm) {
			pBegin = (ULI_TIMEP_FN)GetProcAddress(hWinmm, "timeBeginPeriod");
			pEnd = (ULI_TIMEP_FN)GetProcAddress(hWinmm, "timeEndPeriod");
		}
	}
	if (enable && pBegin) pBegin(1);
	else if (!enable && pEnd) pEnd(1);
}
#else
#include <sys/socket.h>
typedef int ULI_SOCKET;
#define INVALID_SOCKET (-1)
static void uli_win_timer_period(bool enable) { (void)enable; }
#endif
struct UliSocketWrap : public hx::Object {
	ULI_SOCKET socket;
};
static void uli_set_udp_buf_size(Dynamic sockObj, int bytes) {
	if (!sockObj.mPtr) return;
	Dynamic handle = sockObj->__Field(HX_CSTRING("__s"), hx::paccNever);
	if (!handle.mPtr) return;
	ULI_SOCKET s = static_cast<UliSocketWrap*>(handle.mPtr)->socket;
	if (s != (ULI_SOCKET)INVALID_SOCKET && s != 0) {
		setsockopt(s, SOL_SOCKET, SO_RCVBUF, (const char*)&bytes, sizeof(bytes));
		setsockopt(s, SOL_SOCKET, SO_SNDBUF, (const char*)&bytes, sizeof(bytes));
		#ifdef HX_WINDOWS
		// Disable Windows Winsock2 ICMP Port-Unreachable WSAECONNRESET (SIO_UDP_CONNRESET = 0x9800000C)
		// so spraying LAN/STUN/Symmetric candidate ports never throws exceptions on recvfrom()!
		BOOL bNewBehavior = FALSE;
		DWORD dwBytesReturned = 0;
		WSAIoctl(s, 0x9800000C, &bNewBehavior, sizeof(bNewBehavior), NULL, 0, &dwBytesReturned, NULL, NULL);
		#endif
	}
}
')
#end
class OnlineP2PTransfer
{
	public static inline final MAX_SLICE_BYTES:Int = 1360; // mTU-safe payload (1375B UDP < 1400B mobile/VPN/PPPoE MTU; ~13% fewer packets/syscalls)
	public static inline final WINDOW_SIZE:Int = 768; // ~1.04 MB high-BDP WAN in-flight window (saturates >5 MB/s even at 200ms RTT)
	public static inline final MAX_OOO_BUFFER:Int = 960; // > WINDOW_SIZE so in-flight segments are never dropped on single-packet loss
	public static inline final HANDSHAKE_TIMEOUT_SEC:Float = 7.5;
	public static inline final STUN_TIMEOUT_SEC:Float = 2.35;
	public static inline final RETRANSMIT_RTO_SEC:Float = 0.30;
	public static inline final STALL_TIMEOUT_SEC:Float = 20.0;

	static inline final PKT_PUNCH:Int = 0x01;
	static inline final PKT_PUNCH_ACK:Int = 0x02;
	static inline final PKT_DATA:Int = 0x03;
	static inline final PKT_ACK:Int = 0x04;
	static inline final PKT_CLOSE:Int = 0x05;

	static inline final HEADER_LEN:Int = 9; // 4B magic + 4B sessionToken + 1B type
	static inline final DATA_HEADER_LEN:Int = 15; // 9B + 4B seq + 2B payloadLen

	// china-reachable STUN providers first, keeping global fallbacks
	static final STUN_SERVERS:Array<{host:String, port:Int, provider:String}> = [
		{host: 'stun.miwifi.com', port: 3478, provider: 'miwifi'},
		{host: 'stun.qq.com', port: 3478, provider: 'qq'},
		{host: 'stun.chat.bilibili.com', port: 3478, provider: 'bilibili'},
		{host: 'stun.cloudflare.com', port: 3478, provider: 'cloudflare'},
		{host: 'stun.l.google.com', port: 19302, provider: 'google'},
		{host: 'stun.nextcloud.com', port: 443, provider: 'nextcloud'},
		{host: 'stun.voip.blackberry.com', port: 3478, provider: 'blackberry'},
		{host: 'stun1.l.google.com', port: 19302, provider: 'google'},
		{host: 'stun.sipgate.net', port: 3478, provider: 'sipgate'}
	];
	static inline final STUN_FAIL_COOLDOWN_SEC:Float = 25.0;
	static inline final MAX_OFFER_PUBLIC_EPS:Int = 20;
	static inline final MAX_OFFER_LAN_EPS:Int = 4;
	public static inline final MAX_PEER_CANDIDATES:Int = 96;
	public static inline final MAX_PEER_PUBLIC_CANDIDATES:Int = 48;

	public static var lastStunOkProviders:String = 'none';
	public static var lastNatStride:Int = 0;

	public static function prioritizeOfferEndpoints(endpoints:Array<P2PEndpoint>):Array<P2PEndpoint>
	{
		if (endpoints == null || endpoints.length == 0) return [];
		var pub:Array<P2PEndpoint> = [];
		var lan:Array<P2PEndpoint> = [];
		var seen:Map<String, Bool> = new Map();
		for (ep in endpoints)
		{
			if (ep == null || ep.ip == null || ep.port <= 0 || ep.port > 65535) continue;
			var k = '${ep.ip}:${ep.port}';
			if (seen.exists(k)) continue;
			seen.set(k, true);
			if (ep.kind == 'lan') lan.push(ep);
			else pub.push(ep);
		}
		var out:Array<P2PEndpoint> = [];
		for (i in 0...Std.int(Math.min(MAX_OFFER_PUBLIC_EPS, pub.length))) out.push(pub[i]);
		for (i in 0...Std.int(Math.min(MAX_OFFER_LAN_EPS, lan.length))) out.push(lan[i]);
		return out;
	}

	#if sys
	static var _stunIpCache:Map<String, Int> = new Map();
	static var _stunResolving:Map<String, Bool> = new Map();
	static var _stunFailCooldownUntil:Map<String, Float> = new Map();
	static var _stunCacheMutex:Mutex = new Mutex();
	static var _stunPrewarmStarted:Bool = false;

	public static function ensureStunHostResolvedAsync(hostName:String)
	{
		if (hostName == null || hostName.length == 0) return;
		var now = Sys.time();
		_stunCacheMutex.acquire();
		var cachedOk = (_stunIpCache.exists(hostName) && _stunIpCache.get(hostName) != 0);
		var inFlight:Bool = _stunResolving.exists(hostName);
		var coolUntil:Null<Float> = _stunFailCooldownUntil.get(hostName);
		var coolingDown:Bool = (coolUntil != null && now < coolUntil);
		var skip = cachedOk || inFlight || coolingDown;
		if (!skip) _stunResolving.set(hostName, true);
		_stunCacheMutex.release();
		if (skip) return;
		Thread.create(function()
		{
			var ip = 0;
			var t0 = Sys.time();
			try { ip = new Host(hostName).ip; } catch (_:Dynamic) { ip = 0; }
			var ms = Std.int(Math.round((Sys.time() - t0) * 1000.0));
			_stunCacheMutex.acquire();
			if (ip != 0)
			{
				_stunIpCache.set(hostName, ip);
				_stunFailCooldownUntil.remove(hostName);
			}
			else
			{
				_stunFailCooldownUntil.set(hostName, Sys.time() + STUN_FAIL_COOLDOWN_SEC);
			}
			_stunResolving.remove(hostName);
			_stunCacheMutex.release();
			if (ip != 0)
				P2PDebugLog.info('STUN', 'dns_ok host=$hostName ms=$ms');
			else
				P2PDebugLog.warn('STUN', 'dns_fail host=$hostName ms=$ms cooldown=${STUN_FAIL_COOLDOWN_SEC}s');
		});
	}

	public static function prewarmStunCache()
	{
		_stunCacheMutex.acquire();
		_stunPrewarmStarted = true;
		_stunCacheMutex.release();
		for (srv in STUN_SERVERS)
			ensureStunHostResolvedAsync(srv.host);
	}

	public static function configureLargeUdpBuffers(sock:UdpSocket, bytes:Int = 4194304)
	{
		if (sock == null) return;
		#if cpp
		try { untyped __cpp__('uli_set_udp_buf_size({0}, {1})', sock, bytes); } catch (_:Dynamic) {}
		#end
	}

	public static function setHighResTimer(enable:Bool)
	{
		#if cpp
		try { untyped __cpp__('uli_win_timer_period({0})', enable); } catch (_:Dynamic) {}
		#end
	}
	#end

	#if sys
	static var _sessionsMutex:Mutex = new Mutex();
	static var _sessions:Map<String, OnlineP2PSession> = new Map();
	public static var lastMeasuredRttMs(default, null):Int = -1;
	public static var lastRttAtSec(default, null):Float = 0.0;

	public static inline function recordMeasuredRttSec(rttSec:Float)
	{
		if (rttSec > 0.0 && rttSec < 5.0)
		{
			lastMeasuredRttMs = Std.int(Math.max(1, Math.round(rttSec * 1000.0)));
			lastRttAtSec = Sys.time();
		}
	}

	public static function getLiveP2PRttMs():Int
	{
		if (lastMeasuredRttMs <= 0) return -1;
		_sessionsMutex.acquire();
		var hasActive = false;
		for (_ in _sessions) { hasActive = true; break; }
		_sessionsMutex.release();
		if (hasActive)
			return lastMeasuredRttMs;
		return -1;
	}

	public static function hasActiveSession():Bool
	{
		_sessionsMutex.acquire();
		var hasAny = false;
		for (s in _sessions)
		{
			if (s != null && !s.closed && !s.silent)
			{
				hasAny = true;
				break;
			}
		}
		_sessionsMutex.release();
		return hasAny;
	}

	public static function startSession(
		transferId:String,
		isHost:Bool,
		localIps:Array<String>,
		onLocalEndpoints:Array<P2PEndpoint>->Void,
		onHandshakeDone:Bool->OnlineP2PSession->Void,
		?onFrame:Bytes->Void,
		silent:Bool = false
	):OnlineP2PSession
	{
		cancelSession(transferId);
		var sess = new OnlineP2PSession(transferId, isHost, localIps, onLocalEndpoints, onHandshakeDone, onFrame, silent);
		_sessionsMutex.acquire();
		_sessions.set(transferId, sess);
		_sessionsMutex.release();
		sess.start();
		return sess;
	}

	public static function onPeerEndpoints(transferId:String, endpoints:Array<P2PEndpoint>)
	{
		if (transferId == null || endpoints == null) return;
		_sessionsMutex.acquire();
		var sess = _sessions.get(transferId);
		_sessionsMutex.release();
		if (sess != null) sess.addPeerEndpoints(endpoints);
	}

	public static function onPeerFallback(transferId:String)
	{
		if (transferId == null) return;
		_sessionsMutex.acquire();
		var sess = _sessions.get(transferId);
		_sessionsMutex.release();
		if (sess != null) sess.triggerFallback();
	}

	public static function getSession(transferId:String):OnlineP2PSession
	{
		if (transferId == null) return null;
		_sessionsMutex.acquire();
		var sess = _sessions.get(transferId);
		_sessionsMutex.release();
		return sess;
	}

	public static function getEffectiveWindowCap(isSilent:Bool):Int
	{
		if (isSilent) return 64;
		_sessionsMutex.acquire();
		var activeHeavy = 0;
		for (s in _sessions)
		{
			if (s != null && !s.silent && !s.closed && s.connected)
				activeHeavy++;
		}
		_sessionsMutex.release();
		if (activeHeavy <= 1) return WINDOW_SIZE;
		var shared:Int = Std.int(Math.floor(WINDOW_SIZE / activeHeavy));
		return (shared < 128) ? 128 : shared;
	}

	public static function getActiveHeavyCount():Int
	{
		_sessionsMutex.acquire();
		var cnt = 0;
		for (s in _sessions)
		{
			if (s != null && !s.silent && !s.closed && s.connected)
				cnt++;
		}
		_sessionsMutex.release();
		return cnt;
	}

	public static function cancelSession(transferId:String, explicitCancel:Bool = true)
	{
		if (transferId == null || transferId.length == 0) return;
		_sessionsMutex.acquire();
		var sess = _sessions.get(transferId);
		_sessions.remove(transferId);
		var anyLeft = false;
		for (rem in _sessions)
		{
			if (rem != null && !rem.silent) { anyLeft = true; break; }
		}
		if (!anyLeft) lastMeasuredRttMs = -1;
		_sessionsMutex.release();
		if (sess != null)
		{
			if (explicitCancel) sess.markCancelledExplicitly();
			Thread.create(function()
			{
				try { sess.close(explicitCancel); } catch (_:Dynamic) {}
			});
		}
	}

	public static function removeSession(transferId:String, sess:OnlineP2PSession)
	{
		if (transferId == null || transferId.length == 0 || sess == null) return;
		_sessionsMutex.acquire();
		if (_sessions.get(transferId) == sess)
		{
			_sessions.remove(transferId);
			var anyLeft = false;
			for (rem in _sessions)
			{
				if (rem != null && !rem.silent) { anyLeft = true; break; }
			}
			if (!anyLeft) lastMeasuredRttMs = -1;
		}
		_sessionsMutex.release();
	}

	public static function cancelAll()
	{
		var list:Array<OnlineP2PSession> = [];
		_sessionsMutex.acquire();
		for (s in _sessions) list.push(s);
		_sessions.clear();
		lastMeasuredRttMs = -1;
		_sessionsMutex.release();
		if (list.length > 0)
		{
			Thread.create(function()
			{
				for (s in list)
				{
					try { s.close(true); } catch (_:Dynamic) {}
				}
			});
		}
	}

	public static function sendStunProbes(sock:UdpSocket, outTxIds:Array<Bytes>, ?outProviders:Array<String>):Bool
	{
		if (sock == null || outTxIds == null) return false;
		prewarmStunCache();
		var sentAny = false;
		for (srv in STUN_SERVERS)
		{
			var resolvedIp = 0;
			_stunCacheMutex.acquire();
			if (_stunIpCache.exists(srv.host)) resolvedIp = _stunIpCache.get(srv.host);
			_stunCacheMutex.release();
			if (resolvedIp == 0) continue;

			var txId = Bytes.alloc(12);
			for (i in 0...12) txId.set(i, Std.int(Math.random() * 256) & 0xFF);
			outTxIds.push(txId);
			if (outProviders != null) outProviders.push(srv.provider);

			var req = Bytes.alloc(20);
			req.set(0, 0x00); req.set(1, 0x01); // binding request
			req.set(2, 0x00); req.set(3, 0x00); // length = 0
			req.set(4, 0x21); req.set(5, 0x12); req.set(6, 0xA4); req.set(7, 0x42); // magic cookie
			req.blit(8, txId, 0, 12);

			try
			{
				var addr = new Address();
				addr.host = resolvedIp;
				addr.port = srv.port;
				sock.sendTo(req, 0, 20, addr);
				sentAny = true;
			}
			catch (_:Dynamic) {}
		}
		return sentAny;
	}

	public static function discoverStunEndpoints(sock:UdpSocket, timeoutSec:Float = STUN_TIMEOUT_SEC):{endpoints:Array<P2PEndpoint>, isSymmetric:Bool, okProviders:String, natStride:Int}
	{
		var out:Array<P2PEndpoint> = [];
		if (sock == null) return {endpoints: out, isSymmetric: false, okProviders: 'none', natStride: 0};

		var txIds:Array<Bytes> = [];
		var txProviders:Array<String> = [];
		sendStunProbes(sock, txIds, txProviders);

		var recvBuf = Bytes.alloc(512);
		var fromAddr = new Address();
		var startedAt = Sys.time();
		var deadline:Float = startedAt + timeoutSec;
		var firstReplyAt = 0.0;
		var retryCount = 0;
		var seenKeys:Map<String, Bool> = new Map();
		var distinctPorts:Map<Int, Bool> = new Map();
		var distinctPortList:Array<Int> = [];
		var distinctProviders:Map<String, Bool> = new Map();
		var responsesGot = 0;

		while (Sys.time() < deadline)
		{
			var provCount:Int = Lambda.count(distinctProviders);
			if (provCount >= 3 && responsesGot >= 3) break;
			var nowT = Sys.time();
			// after 1st reply, wait briefly (0.85s) so slower trans-Pacific/CN STUN providers can also answer
			// and reveal exact symmetric NAT port stride before punching starts
			if (responsesGot > 0 && firstReplyAt > 0.0 && (nowT - firstReplyAt) >= 0.85 && (provCount >= 2 || (nowT - firstReplyAt) >= 1.25)) break;
			if (retryCount == 0 && (nowT - startedAt) >= 0.25)
			{
				retryCount = 1;
				sendStunProbes(sock, txIds, txProviders);
			}
			else if (responsesGot == 0 && retryCount == 1 && (nowT - startedAt) >= 0.75)
			{
				retryCount = 2;
				sendStunProbes(sock, txIds, txProviders);
			}
			else if (responsesGot == 0 && retryCount == 2 && (nowT - startedAt) >= 1.35)
			{
				retryCount = 3;
				sendStunProbes(sock, txIds, txProviders);
			}
			var gotAny = false;
			while (true)
			{
				var n = 0;
				try { n = sock.readFrom(recvBuf, 0, recvBuf.length, fromAddr); }
				catch (_:Dynamic) { break; }
				if (n < 20) continue;
				gotAny = true;
				for (idx in 0...txIds.length)
				{
					var parsed = parseStunResponse(recvBuf, n, txIds[idx]);
					if (parsed != null)
					{
						responsesGot++;
						if (firstReplyAt <= 0.0) firstReplyAt = Sys.time();
						if (!distinctPorts.exists(parsed.port))
							distinctPortList.push(parsed.port);
						distinctPorts.set(parsed.port, true);
						if (idx < txProviders.length && txProviders[idx] != null)
							distinctProviders.set(txProviders[idx], true);
						var key = '${parsed.ip}:${parsed.port}';
						if (!seenKeys.exists(key))
						{
							seenKeys.set(key, true);
							out.push(parsed);
						}
						break;
					}
				}
			}
			if (!gotAny) Sys.sleep(0.01);
		}

		var isSym = Lambda.count(distinctPorts) > 1;
		var okProvNames:Array<String> = [for (pn in distinctProviders.keys()) pn];
		okProvNames.sort(function(a, b) return a < b ? -1 : (a > b ? 1 : 0));
		var okProvStr:String = okProvNames.length > 0 ? okProvNames.join('+') : 'none';
		lastStunOkProviders = okProvStr;
		var localStride = 0;
		lastNatStride = 0;
		if (isSym)
		{
			for (ep in out) ep.kind = 'sym';
			// include NAT port-stride prediction when two consecutive ports show a small step
			if (distinctPortList.length >= 2 && out.length > 0)
			{
				var baseEp = out[out.length - 1];
				localStride = distinctPortList[distinctPortList.length - 1] - distinctPortList[distinctPortList.length - 2];
				lastNatStride = localStride;
				if (localStride != 0 && localStride >= -64 && localStride <= 64)
				{
					for (step in 1...5)
					{
						var predP:Int = baseEp.port + localStride * step;
						if (predP > 1024 && predP <= 65535)
						{
							var pk = '${baseEp.ip}:$predP';
							if (!seenKeys.exists(pk))
							{
								seenKeys.set(pk, true);
								out.push({ip: baseEp.ip, port: predP, kind: 'sym'});
							}
						}
					}
				}
			}
		}
		P2PDebugLog.info('STUN', 'done ok=$okProvStr eps=${out.length} ports=${distinctPortList.length} sym=$isSym stride=$localStride ms=${Std.int(Math.round((Sys.time() - startedAt) * 1000.0))}');
		return {endpoints: out, isSymmetric: isSym, okProviders: okProvStr, natStride: localStride};
	}

	public static function discoverStunEndpoint(sock:UdpSocket, timeoutSec:Float = STUN_TIMEOUT_SEC):P2PEndpoint
	{
		var res = discoverStunEndpoints(sock, timeoutSec);
		return res.endpoints.length > 0 ? res.endpoints[0] : null;
	}

	public static function tryUpnpMapUdpPort(localIp:String, localPort:Int):Bool
	{
		if (localIp == null || localIp.length == 0 || localPort <= 0 || localPort > 65535) return false;
		var ssdp:UdpSocket = null;
		try
		{
			ssdp = new UdpSocket();
			ssdp.bind(new Host('0.0.0.0'), 0);
			ssdp.setBlocking(false);

			var msearch = 'M-SEARCH * HTTP/1.1\r\n'
				+ 'HOST: 239.255.255.250:1900\r\n'
				+ 'MAN: "ssdp:discover"\r\n'
				+ 'MX: 1\r\n'
				+ 'ST: urn:schemas-upnp-org:device:InternetGatewayDevice:1\r\n\r\n';
			var reqBytes = Bytes.ofString(msearch);
			var mcast = new Address();
			mcast.host = new Host('239.255.255.250').ip;
			mcast.port = 1900;
			ssdp.sendTo(reqBytes, 0, reqBytes.length, mcast);

			var locationUrl:String = null;
			var buf = Bytes.alloc(2048);
			var fromAddr = new Address();
			var deadline = Sys.time() + 0.30;
			while (Sys.time() < deadline && locationUrl == null)
			{
				var n = 0;
				try { n = ssdp.readFrom(buf, 0, buf.length, fromAddr); }
				catch (_:Dynamic) { Sys.sleep(0.01); continue; }
				if (n <= 0) continue;
				var txt = buf.sub(0, n).toString();
				for (line in txt.split('\n'))
				{
					var l = line.trim();
					if (l.toLowerCase().startsWith('location:'))
					{
						locationUrl = l.substr(9).trim();
						break;
					}
				}
			}
			try { ssdp.close(); } catch (_:Dynamic) {}
			ssdp = null;

			if (locationUrl == null || !locationUrl.startsWith('http://')) return false;

			var rest = locationUrl.substr(7);
			var slashIdx = rest.indexOf('/');
			var hostPort = slashIdx >= 0 ? rest.substr(0, slashIdx) : rest;
			var descPath = slashIdx >= 0 ? rest.substr(slashIdx) : '/';
			var colonIdx = hostPort.indexOf(':');
			var gwHost = colonIdx >= 0 ? hostPort.substr(0, colonIdx) : hostPort;
			var gwPort = colonIdx >= 0 ? Std.parseInt(hostPort.substr(colonIdx + 1)) : 80;
			if (gwPort == null || gwPort <= 0) gwPort = 80;

			var descXml = httpSimpleRequest(gwHost, gwPort, 'GET', descPath, null, null, 0.5);
			if (descXml == null || descXml.length == 0) return false;

			var serviceType:String = null;
			var controlUrl:String = null;
			for (st in ['urn:schemas-upnp-org:service:WANIPConnection:1', 'urn:schemas-upnp-org:service:WANIPConnection:2', 'urn:schemas-upnp-org:service:WANPPPConnection:1'])
			{
				var pos = descXml.indexOf(st);
				if (pos < 0) continue;
				var sub = descXml.substr(pos, 1024);
				var cStart = sub.indexOf('<controlURL>');
				var cEnd = sub.indexOf('</controlURL>');
				if (cStart >= 0 && cEnd > cStart)
				{
					serviceType = st;
					controlUrl = sub.substr(cStart + 12, cEnd - (cStart + 12)).trim();
					break;
				}
			}
			if (serviceType == null || controlUrl == null || controlUrl.length == 0) return false;
			if (!controlUrl.startsWith('/')) controlUrl = '/' + controlUrl;

			var soapBody = '<?xml version="1.0"?>'
				+ '<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" s:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/">'
				+ '<s:Body><u:AddPortMapping xmlns:u="$serviceType">'
				+ '<NewRemoteHost></NewRemoteHost>'
				+ '<NewExternalPort>$localPort</NewExternalPort>'
				+ '<NewProtocol>UDP</NewProtocol>'
				+ '<NewInternalPort>$localPort</NewInternalPort>'
				+ '<NewInternalClient>$localIp</NewInternalClient>'
				+ '<NewEnabled>1</NewEnabled>'
				+ '<NewPortMappingDescription>UliEngineP2P</NewPortMappingDescription>'
				+ '<NewLeaseDuration>180</NewLeaseDuration>'
				+ '</u:AddPortMapping></s:Body></s:Envelope>';

			var resp = httpSimpleRequest(gwHost, gwPort, 'POST', controlUrl, soapBody, '"$serviceType#AddPortMapping"', 0.5);
			return resp != null && (resp.indexOf('200 OK') >= 0 || resp.indexOf('AddPortMappingResponse') >= 0);
		}
		catch (_:Dynamic)
		{
			if (ssdp != null) try { ssdp.close(); } catch (_:Dynamic) {}
			return false;
		}
	}

	static function httpSimpleRequest(host:String, port:Int, method:String, path:String, ?body:String, ?soapAction:String, timeoutSec:Float = 0.5):String
	{
		var s:sys.net.Socket = null;
		try
		{
			s = new sys.net.Socket();
			s.setTimeout(timeoutSec);
			s.connect(new Host(host), port);
			var hdr = '$method $path HTTP/1.1\r\nHost: $host:$port\r\nConnection: close\r\n';
			if (body != null)
			{
				var bb = Bytes.ofString(body);
				hdr += 'Content-Type: text/xml; charset="utf-8"\r\n';
				if (soapAction != null) hdr += 'SOAPACTION: $soapAction\r\n';
				hdr += 'Content-Length: ${bb.length}\r\n\r\n';
				s.output.writeString(hdr);
				s.output.writeFullBytes(bb, 0, bb.length);
			}
			else
			{
				hdr += '\r\n';
				s.output.writeString(hdr);
			}
			s.output.flush();
			var res = s.input.readAll().toString();
			try { s.close(); } catch (_:Dynamic) {}
			return res;
		}
		catch (_:Dynamic)
		{
			if (s != null) try { s.close(); } catch (_:Dynamic) {}
			return null;
		}
	}

	public static function parseStunResponse(buf:Bytes, len:Int, txId:Bytes):P2PEndpoint
	{
		if (len < 20) return null;
		// binding success response (0x0101) + magic cookie (0x2112A442)
		if (buf.get(0) != 0x01 || buf.get(1) != 0x01) return null;
		if (buf.get(4) != 0x21 || buf.get(5) != 0x12 || buf.get(6) != 0xA4 || buf.get(7) != 0x42) return null;
		for (i in 0...12)
		{
			if (buf.get(8 + i) != txId.get(i)) return null;
		}
		var msgLen:Int = (buf.get(2) << 8) | buf.get(3);
		var endPos = Std.int(Math.min(len, 20 + msgLen));
		var off = 20;
		var fallbackMapped:P2PEndpoint = null;
		while (off + 4 <= endPos)
		{
			var attrType:Int = (buf.get(off) << 8) | buf.get(off + 1);
			var attrLen:Int = (buf.get(off + 2) << 8) | buf.get(off + 3);
			var valPos:Int = off + 4;
			if (valPos + attrLen > endPos) break;
			if (attrType == 0x0020 && attrLen >= 8 && buf.get(valPos + 1) == 0x01) // XOR-MAPPED-ADDRESS (IPv4)
			{
				var xPort:Int = ((buf.get(valPos + 2) << 8) | buf.get(valPos + 3)) ^ 0x2112;
				var b0:Int = buf.get(valPos + 4) ^ 0x21;
				var b1:Int = buf.get(valPos + 5) ^ 0x12;
				var b2:Int = buf.get(valPos + 6) ^ 0xA4;
				var b3:Int = buf.get(valPos + 7) ^ 0x42;
				if (xPort > 0 && xPort <= 65535)
					return {ip: '$b0.$b1.$b2.$b3', port: xPort, kind: 'stun'};
			}
			else if (attrType == 0x0001 && attrLen >= 8 && buf.get(valPos + 1) == 0x01) // MAPPED-ADDRESS (IPv4)
			{
				var mPort:Int = (buf.get(valPos + 2) << 8) | buf.get(valPos + 3);
				var b0:Int = buf.get(valPos + 4);
				var b1:Int = buf.get(valPos + 5);
				var b2:Int = buf.get(valPos + 6);
				var b3:Int = buf.get(valPos + 7);
				if (mPort > 0 && mPort <= 65535)
					fallbackMapped = {ip: '$b0.$b1.$b2.$b3', port: mPort, kind: 'stun'};
			}
			off = valPos + ((attrLen + 3) & ~3);
		}
		return fallbackMapped;
	}
	#end
}

#if sys
class OnlineP2PSession
{
	public var transferId(default, null):String;
	public var isHost(default, null):Bool;
	public var silent(default, null):Bool = false;
	public var connected(default, null):Bool = false;
	public var closed(default, null):Bool = false;
	public var localPort(default, null):Int = 0;
	public var peerSupportsBundle(default, null):Bool = false;
	public var peerSupportsExtSack(default, null):Bool = false;
	public var peerSupportsLz4(default, null):Bool = false;
	static inline final EXT_SACK_WORDS:Int = 24; // 24 * 32 = 768 bits (covers full WINDOW_SIZE)
	var _sackWordsScratch:Array<Int> = [for (_ in 0...24) 0];
	var _highResTimerHeld:Bool = false;

	// diagnostic counters (zero raw IPs; helps diagnose NAT/firewall failures)
	public var packetsSent(default, null):Int = 0;
	public var packetsRetransmitted(default, null):Int = 0;
	public var packetsReceived(default, null):Int = 0;
	public var simulatedDropRate:Float = 0.0; // 0.0 in production; configurable in unit tests
	public var diagStage(default, null):String = 'init';
	public var diagLocalKinds(default, null):String = 'none';
	public var diagPeerKinds(default, null):String = 'none';
	public var diagPunchesSent(default, null):Int = 0;
	public var diagPunchesRecv(default, null):Int = 0;
	public var diagLastErr(default, null):String = '';
	var _diagPeerKindList:Array<String> = [];

	public var diagHandshakeMs(default, null):Int = 0;
	public var diagLocalNatSym(default, null):Bool = false;
	public var diagLocalNatStride(default, null):Int = 0;
	public var diagStunOk(default, null):String = 'none';
	public var diagUpnpOk(default, null):Bool = false;

	public function getDiagnosticSummary():String
	{
		var errPart:String = (diagLastErr != null && diagLastErr.length > 0) ? (', err=' + diagLastErr) : '';
		var srttMs = Std.int(Math.round(_srtt * 1000.0));
		var natStr:String = diagLocalNatSym ? ('sym(s=' + diagLocalNatStride + ')') : 'cone';
		var upnpStr = diagUpnpOk ? 'ok' : 'no';
		return 'stage=$diagStage, hs_ms=$diagHandshakeMs, local=$diagLocalKinds, peer=$diagPeerKinds, stun_ok=$diagStunOk, nat=$natStr, upnp=$upnpStr, tx=$diagPunchesSent, rx=$diagPunchesRecv, txp=$packetsSent, rxp=$packetsReceived, re=$packetsRetransmitted, srtt_ms=$srttMs, cwnd=$_cwnd$errPart';
	}

	var _token:Int;
	var _localIps:Array<String>;
	var _onLocalEndpoints:Array<P2PEndpoint>->Void;
	var _onHandshakeDone:Bool->OnlineP2PSession->Void;
	var _onFrame:Bytes->Void;

	var _sock:UdpSocket = null;
	var _runLoopActive:Bool = false;
	var _closePktSent:Bool = false;
	var _mutex:Mutex = new Mutex();
	var _peerCandidates:Array<Address> = [];
	var _peerPublicCandidates:Array<Address> = [];
	var _peerHasPublicEp:Bool = false;
	var _peerIsSym:Bool = false;
	var _firstPubEpAt:Float = 0.0;
	var _pubPunchesSent:Int = 0;
	var _remoteAddr:Address = null;
	var _handshakeNotified:Bool = false;
	var _cancelledExplicitly:Bool = false;
	var _fallbackRequested:Bool = false;
	var _lastRemoteActivity:Float = 0;

	// host reliable sender state
	var _nextSendSeq:Int = 0;
	var _remoteCumAck:Int = 0;
	var _unacked:Map<Int, UnackedSegment> = new Map();
	var _cwnd:Int = 48;
	var _ssthresh:Int = 384;
	var _cwndAckAccum:Int = 0;
	var _srtt:Float = 0.12;
	var _rttvar:Float = 0.06;
	var _lastLossAt:Float = 0.0;
	var _winLock:sys.thread.Lock = new sys.thread.Lock();
	var _winWaiters:Int = 0;

	// guest reliable receiver & frame reassembler state
	var _recvCumAck:Int = 0;
	var _oooBuf:Map<Int, Bytes> = new Map();
	var _oooCount:Int = 0;
	var _oooMaxSeq:Int = 0;
	var _ackScratch:Bytes = null;
	var _streamBuf:Bytes = Bytes.alloc(65536);
	var _streamLen:Int = 0;
	var _ackDirty:Bool = false;
	var _pktsSinceAck:Int = 0;
	var _oooSinceAck:Int = 0;
	var _lastAckSentAt:Float = 0;

	public function new(
		transferId:String,
		isHost:Bool,
		localIps:Array<String>,
		onLocalEndpoints:Array<P2PEndpoint>->Void,
		onHandshakeDone:Bool->OnlineP2PSession->Void,
		?onFrame:Bytes->Void,
		silent:Bool = false
	)
	{
		this.transferId = transferId;
		this.isHost = isHost;
		this.silent = silent;
		this._localIps = localIps != null ? localIps.copy() : [];
		this._onLocalEndpoints = onLocalEndpoints;
		this._onHandshakeDone = onHandshakeDone;
		this._onFrame = onFrame;
		this._token = Crc32.make(Bytes.ofString('UP2P:' + transferId));
	}

	public function start()
	{
		Thread.create(runLoop);
	}

	public function addPeerEndpoints(endpoints:Array<P2PEndpoint>)
	{
		if (endpoints == null || closed) return;
		var resolved:Array<Address> = [];
		for (ep in endpoints)
		{
			if (ep == null || ep.ip == null || ep.port <= 0 || ep.port > 65535) continue;
			try
			{
				var addr = new Address();
				addr.host = new Host(ep.ip.trim()).ip;
				addr.port = ep.port;
				resolved.push(addr);
			}
			catch (_:Dynamic) {}
		}
		if (resolved.length == 0) return;

		_mutex.acquire();
		for (idx in 0...resolved.length)
		{
			if (_peerCandidates.length >= OnlineP2PTransfer.MAX_PEER_CANDIDATES) break;
			var a = resolved[idx];
			var dup = false;
			for (ex in _peerCandidates)
			{
				if (ex.host == a.host && ex.port == a.port) { dup = true; break; }
			}
			if (!dup) _peerCandidates.push(a);
		}
		for (ep in endpoints)
		{
			if (ep != null && ep.kind != null)
			{
				if (ep.kind != 'lan')
				{
					if (!_peerHasPublicEp) _firstPubEpAt = Sys.time();
					_peerHasPublicEp = true;
					if (ep.kind == 'sym') _peerIsSym = true;
					if (_peerPublicCandidates.length < OnlineP2PTransfer.MAX_PEER_PUBLIC_CANDIDATES)
					{
						try
						{
							var pa = new Address();
							pa.host = new Host(ep.ip.trim()).ip;
							pa.port = ep.port;
							var pdup = false;
							for (ex in _peerPublicCandidates)
							{
								if (ex.host == pa.host && ex.port == pa.port) { pdup = true; break; }
							}
							if (!pdup) _peerPublicCandidates.push(pa);
						}
						catch (_:Dynamic) {}
					}
				}
				if (!_diagPeerKindList.contains(ep.kind)) _diagPeerKindList.push(ep.kind);
			}
		}
		diagPeerKinds = '${_peerCandidates.length}(' + (_diagPeerKindList.length > 0 ? _diagPeerKindList.join('+') : 'none') + ')';
		_mutex.release();
		P2PDebugLog.info('PEER', 'tid=$transferId recv=${endpoints.length} total=${_peerCandidates.length} pub=${_peerPublicCandidates.length} kinds=$diagPeerKinds');
	}

	public function triggerFallback()
	{
		_mutex.acquire();
		_fallbackRequested = true;
		_mutex.release();
	}

	public function markCancelledExplicitly()
	{
		_mutex.acquire();
		_cancelledExplicitly = true;
		_mutex.release();
	}

	public function isCancelledExplicitly():Bool
	{
		_mutex.acquire();
		var v = _cancelledExplicitly;
		_mutex.release();
		return v;
	}

	public function close(explicitCancel:Bool = false)
	{
		var sockToClose:UdpSocket = null;
		var remote:Address = null;
		var releaseTimer = false;
		var closeHere = false;
		_mutex.acquire();
		if (explicitCancel) _cancelledExplicitly = true;
		if (closed)
		{
			_mutex.release();
			return;
		}
		closed = true;
		connected = false;
		sockToClose = _sock;
		remote = _remoteAddr;
		// Do not close or send on _sock from another thread while runLoop() is in readFrom/sendTo/STUN;
		// closing concurrently causes native SIGSEGV on Android. runLoop() closes its local sock on exit.
		closeHere = !_runLoopActive;
		if (closeHere) _sock = null;
		_unacked.clear();
		_ackDirty = false;
		if (_highResTimerHeld)
		{
			_highResTimerHeld = false;
			releaseTimer = true;
		}
		var wakeWin = _winWaiters > 0;
		_mutex.release();
		if (wakeWin) _winLock.release();
		P2PDebugLog.info('SESSION', 'close tid=$transferId role=${isHost ? "host" : "guest"} cancel=$explicitCancel ${getDiagnosticSummary()}');
		OnlineP2PTransfer.removeSession(transferId, this);
		if (releaseTimer) OnlineP2PTransfer.setHighResTimer(false);

		if (closeHere && sockToClose != null)
		{
			if (remote != null && !_closePktSent)
			{
				_closePktSent = true;
				try
				{
					var closePkt = buildHeader(0x05, 0);
					sockToClose.sendTo(closePkt, 0, closePkt.length, remote);
				}
				catch (_:Dynamic) {}
			}
			try { sockToClose.close(); } catch (_:Dynamic) {}
		}
	}

	public function sendFrame(frame:Bytes):Bool
	{
		if (frame == null || closed || !connected) return false;
		var totalLen:Int = 4 + frame.length;
		var framed = Bytes.alloc(totalLen);
		writeU32BE(framed, 0, frame.length);
		if (frame.length > 0) framed.blit(4, frame, 0, frame.length);

		var pos = 0;
		while (pos < totalLen)
		{
			if (closed || !connected) return false;

			// sliding-window backpressure + batch-send available window with a single lock per burst
			var lastProgressAt = Sys.time();
			var lastObservedAck:Int = _remoteCumAck;
			var avail:Int = 0;
			var sock:UdpSocket = null;
			var remote:Address = null;
			while (true)
			{
				// Share the global WAN window across concurrent non-silent sessions so 2+ heavy uploads
				// never blast 2x WINDOW_SIZE simultaneously and trigger tail-drop stalls.
				var dynCap:Int = OnlineP2PTransfer.getEffectiveWindowCap(silent);
				_mutex.acquire();
				var curAck:Int = _remoteCumAck;
				var inFlight:Int = _nextSendSeq - curAck;
				var lim:Int = _cwnd < dynCap ? _cwnd : dynCap;
				var alive = !closed && connected;
				sock = _sock;
				remote = _remoteAddr;
				if (alive && inFlight < lim)
				{
					var maxBatch:Int = (OnlineP2PTransfer.getActiveHeavyCount() > 1) ? 16 : 48;
					avail = lim - inFlight;
					if (avail > maxBatch) avail = maxBatch;
					_mutex.release();
					break;
				}
				_mutex.release();
				if (!alive) return false;
				if (curAck > lastObservedAck)
				{
					lastObservedAck = curAck;
					lastProgressAt = Sys.time();
				}
				var stalledFor:Float = Sys.time() - lastProgressAt;
				var highLossStall = (packetsSent >= 120 && (packetsRetransmitted * 100) >= (packetsSent * 35) && stalledFor >= 4.0);
				if (highLossStall || stalledFor > OnlineP2PTransfer.STALL_TIMEOUT_SEC)
				{
					diagLastErr = (highLossStall ? 'high_loss_stall' : 'send_stall') + ' (tx=$packetsSent, re=$packetsRetransmitted, ack=$_remoteCumAck, next=$_nextSendSeq)';
					close();
					return false;
				}
				_mutex.acquire();
				_winWaiters++;
				_mutex.release();
				_winLock.wait(0.001);
				_mutex.acquire();
				if (_winWaiters > 0) _winWaiters--;
				_mutex.release();
			}
			if (sock == null || remote == null) return false;

			var batchPkts:Array<Bytes> = [];
			var now = Sys.time();
			_mutex.acquire();
			if (closed || !connected)
			{
				_mutex.release();
				return false;
			}
			var sentInBatch:Int = 0;
			while (sentInBatch < avail && pos < totalLen)
			{
				var sliceLen = Std.int(Math.min(OnlineP2PTransfer.MAX_SLICE_BYTES, totalLen - pos));
				var pkt = Bytes.alloc(15 + sliceLen);
				writeMagicAndToken(pkt, 0x03); // pkt_data
				var seq:Int = ++_nextSendSeq;
				writeU32BE(pkt, 9, seq);
				pkt.set(13, (sliceLen >>> 8) & 0xFF);
				pkt.set(14, sliceLen & 0xFF);
				pkt.blit(15, framed, pos, sliceLen);
				_unacked.set(seq, {seq: seq, pkt: pkt, sentAt: now, retries: 0, dupAcks: 0});
				packetsSent++;
				batchPkts.push(pkt);
				pos += sliceLen;
				sentInBatch++;
			}
			_mutex.release();

			for (pkt in batchPkts)
			{
				try
				{
					if (simulatedDropRate <= 0.0 || Math.random() >= simulatedDropRate)
						sock.sendTo(pkt, 0, pkt.length, remote);
				}
				catch (_:Dynamic) {}
			}

			// adaptive micro-pacing when congestion window is small (< 64) shortly after real loss
			// OR gentle inter-burst pacing when 2+ heavy sessions share the uplink so slow routers avoid tail-drops
			var heavyPeers:Int = OnlineP2PTransfer.getActiveHeavyCount();
			if (_lastLossAt > 0.0 && (now - _lastLossAt) < 0.85 && _cwnd < 64)
			{
				var effCwnd = Math.max(12.0, _cwnd);
				var paceSec = (_srtt * 4.0) / effCwnd;
				if (paceSec < 0.001) paceSec = 0.001;
				else if (paceSec > 0.006) paceSec = 0.006;
				Sys.sleep(paceSec);
			}
			else if (!silent && heavyPeers > 1)
			{
				Sys.sleep(Math.min(0.008, 0.002 * heavyPeers));
			}
		}
		return true;
	}

	public function flush(timeoutSec:Float = 18.0):Bool
	{
		var deadline:Float = Sys.time() + timeoutSec;
		while (Sys.time() < deadline)
		{
			_mutex.acquire();
			var done = (_remoteCumAck >= _nextSendSeq) && !_unacked.keys().hasNext();
			var alive = !closed && connected;
			_mutex.release();
			if (done) return true;
			if (!alive) return false;
			_mutex.acquire();
			_winWaiters++;
			_mutex.release();
			_winLock.wait(0.004);
			_mutex.acquire();
			if (_winWaiters > 0) _winWaiters--;
			_mutex.release();
		}
		return false;
	}

	function notifyHandshake(ok:Bool)
	{
		_mutex.acquire();
		if (_handshakeNotified || (!ok && _cancelledExplicitly))
		{
			_handshakeNotified = true;
			_mutex.release();
			return;
		}
		_handshakeNotified = true;
		_mutex.release();
		if (_onHandshakeDone != null)
		{
			try { _onHandshakeDone(ok, this); } catch (_:Dynamic) {}
		}
	}

	function runLoop()
	{
		var sock:UdpSocket = null;
		_mutex.acquire();
		_runLoopActive = true;
		_mutex.release();
		try
		{
			sock = new UdpSocket();
			sock.bind(new Host('0.0.0.0'), 0);
			localPort = sock.host().port;
			sock.setBlocking(false);
			OnlineP2PTransfer.configureLargeUdpBuffers(sock, 2097152);
			OnlineP2PTransfer.setHighResTimer(true);
			_highResTimerHeld = true;

			_mutex.acquire();
			if (closed)
			{
				_mutex.release();
				notifyHandshake(false);
				throw 'closed_before_start';
			}
			_sock = sock;
			_mutex.release();

			// gather tier 1 (LAN) IMMEDIATELY, prioritizing real wi-Fi/Ethernet IPs ahead of virtual adapters
			diagStage = 'gather_lan';
			var endpoints:Array<P2PEndpoint> = [];
			var seenKey:Map<String, Bool> = new Map();
			var localKindTags:Array<String> = [];
			var primaryLanIp = '';
			var sortedIps:Array<String> = [];
			for (lip in _localIps)
			{
				if (lip == null) continue;
				var clean = lip.trim();
				if (clean.length > 0 && !sortedIps.contains(clean)) sortedIps.push(clean);
			}
			inline function lanPriority(ip:String):Int
			{
				if (ip.startsWith('192.168.') && !ip.startsWith('192.168.56.') && !ip.startsWith('192.168.137.')) return 0;
				if (ip.startsWith('10.')) return 1;
				if (ip.startsWith('192.168.')) return 2;
				if (ip.startsWith('172.')) return 3;
				return 4;
			}
			sortedIps.sort(function(a, b) return lanPriority(a) - lanPriority(b));
			for (clean in sortedIps)
			{
				if (endpoints.length >= 5) break;
				if (primaryLanIp.length == 0) primaryLanIp = clean;
				var k = '$clean:$localPort';
				if (!seenKey.exists(k))
				{
					seenKey.set(k, true);
					endpoints.push({ip: clean, port: localPort, kind: 'lan'});
					if (!localKindTags.contains('lan')) localKindTags.push('lan');
				}
			}
			if (endpoints.length > 0 && _onLocalEndpoints != null && !closed)
			{
				diagLocalKinds = '${endpoints.length}(' + localKindTags.join('+') + ')';
				try { _onLocalEndpoints(OnlineP2PTransfer.prioritizeOfferEndpoints(endpoints)); } catch (_:Dynamic) {}
			}

			// tier 4: best-effort UPnP-IGD on both host & guest in background so either router opens UDP without stalling STUN
			var upnpMapped = false;
			if (primaryLanIp.length > 0)
			{
				var uLanIp = primaryLanIp;
				var uPort = localPort;
				Thread.create(function()
				{
					var mapped = OnlineP2PTransfer.tryUpnpMapUdpPort(uLanIp, uPort);
					if (mapped && !closed)
					{
						_mutex.acquire();
						upnpMapped = true;
						diagUpnpOk = true;
						_mutex.release();
					}
				});
			}

			// tier 2 & 3: multi-STUN discovery (runs immediately without waiting for UPnP)
			diagStage = 'stun';
			var stunRes = OnlineP2PTransfer.discoverStunEndpoints(sock, OnlineP2PTransfer.STUN_TIMEOUT_SEC);
			diagLocalNatSym = stunRes.isSymmetric;
			diagLocalNatStride = stunRes.natStride;
			diagStunOk = stunRes.okProviders;
			var addedPublic = false;
			var publicIpForUpnp = '';
			for (sep in stunRes.endpoints)
			{
				if (publicIpForUpnp.length == 0) publicIpForUpnp = sep.ip;
				var k = '${sep.ip}:${sep.port}';
				if (!seenKey.exists(k))
				{
					seenKey.set(k, true);
					endpoints.push(sep);
					if (!localKindTags.contains(sep.kind)) localKindTags.push(sep.kind);
					addedPublic = true;
				}
				_mutex.acquire();
				var curUpnp = upnpMapped;
				_mutex.release();
				if (curUpnp && sep.port != localPort)
				{
					// router mapped our exact localPort externally via UPnP -> advertise it too
					var uk = '${sep.ip}:$localPort';
					if (!seenKey.exists(uk))
					{
						seenKey.set(uk, true);
						endpoints.push({ip: sep.ip, port: localPort, kind: 'upnp'});
						if (!localKindTags.contains('upnp')) localKindTags.push('upnp');
						addedPublic = true;
					}
				}
			}
			if (endpoints.length == 0)
			{
				// loopback fallback for local single-machine testing
				endpoints.push({ip: '127.0.0.1', port: localPort, kind: 'lan'});
				localKindTags.push('lo');
				addedPublic = true;
			}
			diagLocalKinds = '${endpoints.length}(' + (localKindTags.length > 0 ? localKindTags.join('+') : 'none') + ')';

			if (addedPublic && _onLocalEndpoints != null && !closed)
			{
				try { _onLocalEndpoints(OnlineP2PTransfer.prioritizeOfferEndpoints(endpoints)); } catch (_:Dynamic) {}
			}

			// simultaneous Multi-Tier UDP hole punching phase (strict budget <= HANDSHAKE_TIMEOUT_SEC)
			diagStage = 'punch';
			var hasLocalPublic = false;
			for (ktag in localKindTags)
			{
				if (ktag != 'lan' && ktag != 'lo') { hasLocalPublic = true; break; }
			}
			var lateStunTxIds:Array<Bytes> = [];
			var lastLateStunSent:Float = 0;
			var estRttMs = Std.int(Math.max(OnlineManager.pingMs, OnlineP2PTransfer.lastMeasuredRttMs));
			var rttBoostSec:Float = (estRttMs >= 500) ? 4.2 : ((estRttMs >= 250) ? 2.4 : 0.0);
			var punchStart = Sys.time();
			var punchDeadline:Float = punchStart + OnlineP2PTransfer.HANDSHAKE_TIMEOUT_SEC + rttBoostSec;
			var extendedForPub = false;
			var lastPunchSent:Float = 0;
			var lastSpraySent:Float = 0;
			var lastEpReemitAt:Float = punchStart;
			var recvBuf = Bytes.alloc(2048);
			var fromAddr = new Address();
			var roleByte:Int = isHost ? 1 : 2;
			var punchPkt = buildHeader(0x01, 2);
			punchPkt.set(9, roleByte);
			punchPkt.set(10, 0x07); // caps: bit0 = MAGIC_MOD_BUNDLE (0x03), bit1 = extended SACK, bit2 = LZ4 FastCodec
			var punchAckPkt = buildHeader(0x02, 2);
			punchAckPkt.set(9, roleByte);
			punchAckPkt.set(10, 0x07);

			while (!closed && !connected && Sys.time() < punchDeadline)
			{
				_mutex.acquire();
				var fb = _fallbackRequested;
				var cands = _peerCandidates.copy();
				var pubCands = _peerPublicCandidates.copy();
				var hasPub = _peerHasPublicEp;
				var peerSym = _peerIsSym;
				var firstPubAt = _firstPubEpAt;
				var lateUpnp = upnpMapped;
				_mutex.release();
				if (fb) break;

				var nowLoop = Sys.time();
				if (!hasLocalPublic && (nowLoop - lastLateStunSent) >= 0.45)
				{
					lastLateStunSent = nowLoop;
					if (lateStunTxIds.length > 24) lateStunTxIds.splice(0, lateStunTxIds.length - 12);
					OnlineP2PTransfer.sendStunProbes(sock, lateStunTxIds);
				}

				if (lateUpnp && publicIpForUpnp.length > 0)
				{
					var uk = '$publicIpForUpnp:$localPort';
					if (!seenKey.exists(uk))
					{
						seenKey.set(uk, true);
						endpoints.push({ip: publicIpForUpnp, port: localPort, kind: 'upnp'});
						if (!localKindTags.contains('upnp')) localKindTags.push('upnp');
						hasLocalPublic = true;
						diagLocalKinds = '${endpoints.length}(' + localKindTags.join('+') + ')';
						if (_onLocalEndpoints != null && !closed)
						{
							try { _onLocalEndpoints(OnlineP2PTransfer.prioritizeOfferEndpoints(endpoints)); } catch (_:Dynamic) {}
						}
					}
				}

				var now = Sys.time();
				// extend NAT punch window if peer STUN endpoint arrived late
				if (hasPub && !extendedForPub)
				{
					extendedForPub = true;
					var minDl = now + 5.8 + rttBoostSec;
					if (minDl > punchDeadline) punchDeadline = minDl;
				}
				// re-emit our complete endpoint list (including STUN/UPnP) periodically while still punching
				// so a peer that only caught our early 1(lan) offer never stays stuck without our public IP
				if (endpoints.length > 0 && _onLocalEndpoints != null && (cands.length == 0 || !hasPub || (hasLocalPublic && diagPunchesRecv == 0)) && (now - lastEpReemitAt) >= 1.0)
				{
					lastEpReemitAt = now;
					try { _onLocalEndpoints(OnlineP2PTransfer.prioritizeOfferEndpoints(endpoints)); } catch (_:Dynamic) {}
				}
				if (cands.length > 0 && (now - lastPunchSent) >= 0.045)
				{
					lastPunchSent = now;
					for (c in cands)
					{
						try
						{
							sock.sendTo(punchPkt, 0, punchPkt.length, c);
							diagPunchesSent++;
							if (hasPub) _pubPunchesSent++;
						}
						catch (e:Dynamic) { if (diagLastErr.length == 0) diagLastErr = Std.string(e); }
					}
				}

				var pubElapsed:Float = (firstPubAt > 0.0) ? (now - firstPubAt) : (now - punchStart);
				var sprayDelay:Float = peerSym ? 0.25 : 0.75;
				var sprayPeriod:Float = peerSym ? 0.22 : 0.28;
				if (pubCands.length > 0 && pubElapsed >= sprayDelay && (now - lastSpraySent) >= sprayPeriod)
				{
					lastSpraySent = now;
					var widePhase = (pubElapsed >= 2.1 && diagPunchesRecv == 0);
					var loD:Int = widePhase ? (peerSym ? -36 : -20) : (peerSym ? -14 : -8);
					var hiD:Int = widePhase ? (peerSym ? 120 : 64) : (peerSym ? 60 : 32);
					for (c in pubCands)
					{
						var baseP:Int = c.port;
						var sprayAddr = new Address();
						sprayAddr.host = c.host;
						for (delta in loD...hiD)
						{
							if (delta == 0) continue;
							var tp:Int = baseP + delta;
							if (tp > 1024 && tp <= 65535)
							{
								sprayAddr.port = tp;
								try { sock.sendTo(punchPkt, 0, punchPkt.length, sprayAddr); } catch (_:Dynamic) {}
							}
						}
					}
				}

				// Both peers behind strict symmetric NAT (common on mobile 4G/CGNAT): fail fast into Cloud Drop
				// after initial predicted-port spray instead of idling 5-9s with zero replies.
				if (diagLocalNatSym && peerSym && hasLocalPublic && hasPub && firstPubAt > 0 && cands.length > 0 && diagPunchesRecv == 0 && _pubPunchesSent >= 24 && (now - firstPubAt) >= (2.4 + rttBoostSec * 0.5))
				{
					if (diagLastErr.length == 0) diagLastErr = 'symmetric_nat_fast_fallback';
					break;
				}
				if (hasLocalPublic && hasPub && firstPubAt > 0 && cands.length > 0 && diagPunchesRecv == 0 && _pubPunchesSent >= 64 && (now - firstPubAt) >= (5.2 + rttBoostSec))
				{
					if (diagLastErr.length == 0) diagLastErr = 'no_udp_reply (CGNAT/firewall)';
					break;
				}

				var gotAny = false;
				while (!closed)
				{
					var n = 0;
					try { n = sock.readFrom(recvBuf, 0, recvBuf.length, fromAddr); }
					catch (_:Dynamic) { break; }
					if (n >= 20 && !hasLocalPublic && lateStunTxIds.length > 0 && recvBuf.get(0) == 0x01 && recvBuf.get(1) == 0x01)
					{
						for (txId in lateStunTxIds)
						{
							var parsedStun = OnlineP2PTransfer.parseStunResponse(recvBuf, n, txId);
							if (parsedStun != null)
							{
								if (publicIpForUpnp.length == 0) publicIpForUpnp = parsedStun.ip;
								var sk = '${parsedStun.ip}:${parsedStun.port}';
								if (!seenKey.exists(sk))
								{
									seenKey.set(sk, true);
									endpoints.push(parsedStun);
									if (!localKindTags.contains(parsedStun.kind)) localKindTags.push(parsedStun.kind);
									hasLocalPublic = true;
									diagLocalKinds = '${endpoints.length}(' + localKindTags.join('+') + ')';
									if (_onLocalEndpoints != null && !closed)
									{
										try { _onLocalEndpoints(OnlineP2PTransfer.prioritizeOfferEndpoints(endpoints)); } catch (_:Dynamic) {}
									}
								}
								break;
							}
						}
					}
					if (n < 9 || !matchesMagicAndToken(recvBuf)) continue;
					gotAny = true;
					var pType:Int = recvBuf.get(8);
					if (pType == 0x01 || pType == 0x02) // PUNCH or PUNCH_ACK
					{
						diagPunchesRecv++;
						if (n >= 11)
						{
							var capsByte:Int = recvBuf.get(10);
							if ((capsByte & 0x01) != 0) peerSupportsBundle = true;
							if ((capsByte & 0x02) != 0) peerSupportsExtSack = true;
							if ((capsByte & 0x04) != 0) peerSupportsLz4 = true;
						}
						// reply immediately with PUNCH_ACK to the exact source address (handles NAT port translation)
						var locked = new Address();
						locked.host = fromAddr.host;
						locked.port = fromAddr.port;
						try { sock.sendTo(punchAckPkt, 0, punchAckPkt.length, locked); } catch (_:Dynamic) {}

						if (pType == 0x02 || !isHost)
						{
							// both sides saw punch-through (or guest received host punch and replied with ACK)
							_mutex.acquire();
							_remoteAddr = locked;
							connected = true;
							_lastRemoteActivity = Sys.time();
							_mutex.release();
							try { sock.sendTo(punchAckPkt, 0, punchAckPkt.length, locked); } catch (_:Dynamic) {}
							break;
						}
						else
						{
							// host received guest's PUNCH first -> send PUNCH_ACK and also lock remoteAddr
							_mutex.acquire();
							_remoteAddr = locked;
							connected = true;
							_lastRemoteActivity = Sys.time();
							_mutex.release();
							try { sock.sendTo(punchAckPkt, 0, punchAckPkt.length, locked); } catch (_:Dynamic) {}
							break;
						}
					}
				}
				if (!connected && !gotAny) Sys.sleep(0.008);
			}

			if (!connected || closed)
			{
				diagHandshakeMs = Std.int(Math.round((Sys.time() - punchStart) * 1000.0));
				if (diagLastErr.length == 0)
					diagLastErr = _fallbackRequested ? 'peer_fallback' : (_peerCandidates.length == 0 ? 'no_peer_endpoints' : 'handshake_timeout');
				P2PDebugLog.warn('SESSION', 'handshake_fail tid=$transferId role=${isHost ? "host" : "guest"} ${getDiagnosticSummary()}');
				close();
				notifyHandshake(false);
				return;
			}

			diagHandshakeMs = Std.int(Math.round((Sys.time() - punchStart) * 1000.0));
			P2PDebugLog.info('SESSION', 'handshake_ok tid=$transferId role=${isHost ? "host" : "guest"} ${getDiagnosticSummary()}');
			notifyHandshake(true);

			// active reliable UDP transfer loop (includes live bidirectional 0x06/0x07 P2P RTT probes)
			var lastRetransCheck = Sys.time();
			var lastP2pPingSent = 0.0;
			var lastStatsLogAt:Float = lastRetransCheck;
			var p2pPingPkt = buildHeader(0x06, 4);
			var p2pPongPkt = buildHeader(0x07, 4);
			while (!closed && connected)
			{
				var gotPkt = false;
				var batchCount = 0;
				while (!closed && batchCount < 128)
				{
					var n = 0;
					try { n = sock.readFrom(recvBuf, 0, recvBuf.length, fromAddr); }
					catch (_:Dynamic) { break; }
					if (n < 9 || !matchesMagicAndToken(recvBuf)) continue;
					gotPkt = true;
					batchCount++;

					var pType:Int = recvBuf.get(8);
					_lastRemoteActivity = Sys.time();

					if (pType == 0x01) // late PUNCH from peer -> echo PUNCH_ACK
					{
						try { sock.sendTo(punchAckPkt, 0, punchAckPkt.length, fromAddr); } catch (_:Dynamic) {}
					}
					else if (pType == 0x06 && n >= 13) // PKT_PING -> echo PKT_PONG immediately
					{
						p2pPongPkt.blit(9, recvBuf, 9, 4);
						try { sock.sendTo(p2pPongPkt, 0, p2pPongPkt.length, fromAddr); } catch (_:Dynamic) {}
					}
					else if (pType == 0x07 && n >= 13) // PKT_PONG -> measure live P2P RTT on both guest & host
					{
						var sentTicks:Int = readU32BE(recvBuf, 9);
						var nowTicks:Int = Std.int(Math.floor(Sys.time() * 1000.0)) & 0x7FFFFFFF;
						var diffMs:Int = nowTicks - sentTicks;
						if (diffMs >= 1 && diffMs < 5000)
						{
							var sampleRtt = diffMs / 1000.0;
							_srtt = 0.70 * _srtt + 0.30 * sampleRtt;
							if (_nextSendSeq == 0)
							{
								if (_srtt >= 0.16 && _cwnd > 24)
									_cwnd = 24; // avoid bursting 48 UDP packets into high-RTT international queues
								else if (_srtt > 0.0 && _srtt < 0.04 && _cwnd < 128)
									_cwnd = 128; // ramp quickly on low-RTT / LAN links
							}
							if (!silent) OnlineP2PTransfer.recordMeasuredRttSec(_srtt);
						}
					}
					else if (pType == 0x03 && n >= 15) // PKT_DATA (Guest)
					{
						var seq:Int = readU32BE(recvBuf, 9);
						var pLen:Int = (recvBuf.get(13) << 8) | recvBuf.get(14);
						if (pLen >= 0 && 15 + pLen <= n)
						{
							packetsReceived++;
							handleIncomingDataSlice(seq, recvBuf, 15, pLen, sock);
						}
					}
					else if (pType == 0x04 && n >= 17) // PKT_ACK (Host: 17B legacy 32-bit SACK or up to 109B 768-bit extended SACK)
					{
						var cumAck:Int = readU32BE(recvBuf, 9);
						var sackWords = Std.int((n - 13) / 4);
						if (sackWords > EXT_SACK_WORDS) sackWords = EXT_SACK_WORDS;
						for (wi in 0...sackWords)
							_sackWordsScratch[wi] = readU32BE(recvBuf, 13 + wi * 4);
						handleIncomingAck(cumAck, _sackWordsScratch, sackWords, sock);
					}
					else if (pType == 0x05) // pkt_close
					{
						close();
						break;
					}
				}

				if (closed) break;

				var now = Sys.time();
				if (_lastRemoteActivity > 0.0 && (now - _lastRemoteActivity) > OnlineP2PTransfer.STALL_TIMEOUT_SEC)
				{
					diagLastErr = 'peer_timeout';
					close();
					break;
				}
				if ((now - lastP2pPingSent) >= 0.45)
				{
					lastP2pPingSent = now;
					var remoteNow = _remoteAddr;
					if (remoteNow != null)
					{
						var nowTicks:Int = Std.int(Math.floor(now * 1000.0)) & 0x7FFFFFFF;
						writeU32BE(p2pPingPkt, 9, nowTicks);
						try { sock.sendTo(p2pPingPkt, 0, p2pPingPkt.length, remoteNow); } catch (_:Dynamic) {}
					}
				}
				if (!isHost && _ackDirty && (now - _lastAckSentAt) >= 0.004)
				{
					sendAckNow(sock);
				}

				if (isHost && (now - lastRetransCheck) >= 0.010)
				{
					lastRetransCheck = now;
					checkRetransmits(now, sock);
				}
				if ((now - lastStatsLogAt) >= 2.0)
				{
					lastStatsLogAt = now;
					P2PDebugLog.info('STATS', 'tid=$transferId ${getDiagnosticSummary()}');
				}

				if (!gotPkt)
				{
					var hasActiveWork = false;
					if (isHost)
					{
						_mutex.acquire();
						hasActiveWork = _unacked.keys().hasNext();
						_mutex.release();
					}
					else
					{
						hasActiveWork = _ackDirty;
					}
					var waitSec:Float = hasActiveWork ? 0.002 : 0.015;
					try { sys.net.Socket.select([sock], null, null, waitSec); }
					catch (_:Dynamic) { Sys.sleep(hasActiveWork ? 0.001 : 0.010); }
				}
			}
		}
		catch (e:Dynamic)
		{
			if (Std.string(e) != 'closed_before_start')
				diagLastErr = Std.string(e);
			close();
			notifyHandshake(false);
		}
		var finalRemote:Address = null;
		var sendClose = false;
		var releaseTimerFinal = false;
		_mutex.acquire();
		_runLoopActive = false;
		_sock = null;
		if (!_closePktSent && _remoteAddr != null)
		{
			_closePktSent = true;
			finalRemote = _remoteAddr;
			sendClose = true;
		}
		if (_highResTimerHeld)
		{
			_highResTimerHeld = false;
			releaseTimerFinal = true;
		}
		_unacked.clear();
		_mutex.release();
		if (releaseTimerFinal) OnlineP2PTransfer.setHighResTimer(false);
		if (sock != null)
		{
			if (sendClose && finalRemote != null)
			{
				try
				{
					var closePkt = buildHeader(0x05, 0);
					sock.sendTo(closePkt, 0, closePkt.length, finalRemote);
				}
				catch (_:Dynamic) {}
			}
			try { sock.close(); } catch (_:Dynamic) {}
		}
		// release session buffers only after runLoop exits so there is zero thread contention on _streamBuf / _oooBuf
		_oooBuf.clear();
		_oooCount = 0;
		_oooMaxSeq = 0;
		_streamBuf = Bytes.alloc(65536);
		_streamLen = 0;
		OnlineP2PTransfer.removeSession(transferId, this);
	}

	function handleIncomingDataSlice(seq:Int, src:Bytes, off:Int, len:Int, sock:UdpSocket)
	{
		if (seq <= 0) return;
		if (seq <= _recvCumAck)
		{
			// duplicate segment -> ACK immediately so sender advances window
			sendAckNow(sock);
			return;
		}
		if (seq == _recvCumAck + 1)
		{
			appendStreamSlice(src, off, len);
			_recvCumAck = seq;
			while (_oooBuf.exists(_recvCumAck + 1))
			{
				var nextSeq:Int = _recvCumAck + 1;
				var nextData = _oooBuf.get(nextSeq);
				_oooBuf.remove(nextSeq);
				if (_oooCount > 0) _oooCount--;
				if (nextData != null) appendStreamSlice(nextData, 0, nextData.length);
				_recvCumAck = nextSeq;
			}
			if (_oooCount <= 0)
			{
				_oooCount = 0;
				_oooMaxSeq = _recvCumAck;
			}
			drainCompletedFrames();
			_ackDirty = true;
			_pktsSinceAck++;
			var ackEvery:Int = peerSupportsExtSack ? 16 : 8;
			if (_pktsSinceAck >= ackEvery)
				sendAckNow(sock);
		}
		else if (seq <= _recvCumAck + OnlineP2PTransfer.MAX_OOO_BUFFER)
		{
			if (!_oooBuf.exists(seq))
			{
				_oooBuf.set(seq, src.sub(off, len));
				_oooCount++;
				if (seq > _oooMaxSeq) _oooMaxSeq = seq;
			}
			// out-of-order gap detected
			_ackDirty = true;
			_oooSinceAck++;
			var nowO = Sys.time();
			if (_oooSinceAck == 1 || _oooSinceAck >= 4 || (nowO - _lastAckSentAt) >= 0.006)
			{
				_oooSinceAck = 0;
				sendAckNow(sock);
			}
		}
	}

	function sendAckNow(sock:UdpSocket)
	{
		var remote:Address = _remoteAddr;
		if (sock == null || remote == null) return;
		var wordCount:Int = peerSupportsExtSack ? EXT_SACK_WORDS : 1;
		var pktLen:Int = 13 + wordCount * 4;
		if (_ackScratch == null)
		{
			_ackScratch = Bytes.alloc(13 + EXT_SACK_WORDS * 4);
			writeMagicAndToken(_ackScratch, 0x04);
		}
		writeU32BE(_ackScratch, 9, _recvCumAck);
		if (_oooCount <= 0)
		{
			for (wi in 0...wordCount)
				writeU32BE(_ackScratch, 13 + wi * 4, 0);
		}
		else
		{
			var maxBitWord = Std.int(((_oooMaxSeq - (_recvCumAck + 1)) >> 5) + 1);
			if (maxBitWord < 0) maxBitWord = 0;
			if (maxBitWord > wordCount) maxBitWord = wordCount;
			for (wi in 0...maxBitWord)
			{
				var wMask = 0;
				var baseSeq:Int = _recvCumAck + 1 + wi * 32;
				for (bit in 0...32)
				{
					var s:Int = baseSeq + bit;
					if (s > _oooMaxSeq) break;
					if (_oooBuf.exists(s))
						wMask |= (1 << bit);
				}
				writeU32BE(_ackScratch, 13 + wi * 4, wMask);
			}
			for (wi in maxBitWord...wordCount)
				writeU32BE(_ackScratch, 13 + wi * 4, 0);
		}
		try { sock.sendTo(_ackScratch, 0, pktLen, remote); } catch (_:Dynamic) {}
		_ackDirty = false;
		_pktsSinceAck = 0;
		_oooSinceAck = 0;
		_lastAckSentAt = Sys.time();
	}

	function handleIncomingAck(cumAck:Int, sackWords:Array<Int>, wordCount:Int, sock:UdpSocket)
	{
		var fastRetransList:Array<Bytes> = [];
		var remote:Address = null;
		var now = Sys.time();

		var wokeWindow = false;
		_mutex.acquire();
		// reject corrupted or spoofed cumAck beyond _nextSendSeq to prevent billion-iteration freeze / window corruption
		if (cumAck < 0 || cumAck > _nextSendSeq)
		{
			_mutex.release();
			return;
		}
		remote = _remoteAddr;
		if (cumAck > _remoteCumAck)
		{
			var ackedDelta:Int = cumAck - _remoteCumAck;
			var ackedSeg = _unacked.get(cumAck);
			if (ackedSeg != null && ackedSeg.retries == 0)
			{
				var sampleRtt = Math.max(0.005, Math.min(2.0, now - ackedSeg.sentAt));
				_rttvar = 0.75 * _rttvar + 0.25 * Math.abs(_srtt - sampleRtt);
				_srtt = 0.875 * _srtt + 0.125 * sampleRtt;
				if (!silent) OnlineP2PTransfer.recordMeasuredRttSec(_srtt);
			}
			for (s in (_remoteCumAck + 1)...(cumAck + 1))
				_unacked.remove(s);
			_remoteCumAck = cumAck;
			if (_cwnd < OnlineP2PTransfer.WINDOW_SIZE)
			{
				if (_cwnd < _ssthresh)
				{
					// responsive slow-start matching delayed-ACK stride (up to +8 per ACK)
					var step:Int = ackedDelta > 8 ? 8 : ackedDelta;
					_cwnd = Std.int(Math.min(OnlineP2PTransfer.WINDOW_SIZE, _cwnd + step));
				}
				else
				{
					// high-BDP WAN congestion avoidance: recover (~+max(2, cwnd/16) per RTT) instead of crawling +1/RTT for 45s
					_cwndAckAccum += ackedDelta;
					if (_cwndAckAccum >= _cwnd)
					{
						_cwndAckAccum -= _cwnd;
						var inc:Int = _cwnd >> 4;
						if (inc < 2) inc = 2;
						_cwnd = Std.int(Math.min(OnlineP2PTransfer.WINDOW_SIZE, _cwnd + inc));
					}
				}
			}
			wokeWindow = true;
		}
		var highestSackBit = -1;
		for (wi in 0...wordCount)
		{
			var wm:Int = sackWords[wi];
			if (wm == 0) continue;
			var baseBit:Int = wi * 32;
			for (bit in 0...32)
			{
				if ((wm & (1 << bit)) != 0)
				{
					_unacked.remove(_remoteCumAck + 1 + baseBit + bit);
					highestSackBit = baseBit + bit;
				}
			}
		}
		if (highestSackBit >= 0)
		{
			// multi-gap selective SACK retransmit across missing holes ahead of highest received SACK block
			// use >= 1.25 * _srtt and dupAcks >= 3 so normal trans-Pacific jitter doesn't trigger spurious retransmits
			var reGapCooldown = Math.max(0.060, _srtt * 1.25);
			var lossCooldown = Math.max(0.35, _srtt * 1.10);
			var maxGapBit:Int = highestSackBit > 64 ? 64 : highestSackBit;
			for (gBit in 0...(maxGapBit + 1))
			{
				if (fastRetransList.length >= 6) break;
				var gWord:Int = gBit >> 5;
				if (gWord < wordCount && (sackWords[gWord] & (1 << (gBit & 31))) != 0) continue;
				var gapSeq:Int = _remoteCumAck + 1 + gBit;
				var missing = _unacked.get(gapSeq);
				if (missing != null)
				{
					missing.dupAcks++;
					if (missing.dupAcks >= 3 && (now - missing.sentAt) >= reGapCooldown)
					{
						missing.sentAt = now;
						missing.dupAcks = 0;
						missing.retries++;
						packetsRetransmitted++;
						fastRetransList.push(missing.pkt);
						if ((now - _lastLossAt) >= lossCooldown)
						{
							_lastLossAt = now;
							// softer multiplicative backoff on high-RTT links so jitter doesn't collapse cwnd to 8
							var fastFactor:Float = (_srtt >= 0.16) ? 0.78 : 0.72;
							_ssthresh = Std.int(Math.max(16, Math.round(_cwnd * fastFactor)));
							_cwnd = Std.int(Math.max(8, _ssthresh));
							_cwndAckAccum = 0;
						}
					}
				}
			}
		}
		var shouldWake = wokeWindow && _winWaiters > 0;
		_mutex.release();
		if (shouldWake) _winLock.release();

		if (fastRetransList.length > 0 && sock != null && remote != null)
		{
			for (fp in fastRetransList)
				try { sock.sendTo(fp, 0, fp.length, remote); } catch (_:Dynamic) {}
		}
	}

	function checkRetransmits(now:Float, sock:UdpSocket)
	{
		var toSend:Array<Bytes> = [];
		var remote:Address = null;
		var dead = false;

		_mutex.acquire();
		remote = _remoteAddr;
		var baseRto = Math.max(OnlineP2PTransfer.RETRANSMIT_RTO_SEC, Math.min(2.5, _srtt * 2.0 + 4.0 * _rttvar));
		var expired:Array<UnackedSegment> = [];
		for (seg in _unacked)
		{
			var mult:Float = (seg.retries <= 3) ? 1.0 : ((seg.retries <= 8) ? 2.0 : ((seg.retries <= 16) ? 4.0 : 6.0));
			var rto = Math.min(2.5, baseRto * mult);
			if ((now - seg.sentAt) >= rto)
				expired.push(seg);
		}
		if (expired.length > 0)
		{
			expired.sort(function(a, b) return a.seq - b.seq);
			var rtoLossCooldown = Math.max(0.35, _srtt * 1.10);
			var isolatedWanLoss:Bool = (_srtt >= 0.16 && expired.length == 1 && expired[0].retries == 0);
			if (!isolatedWanLoss && (now - _lastLossAt) >= rtoLossCooldown)
			{
				_lastLossAt = now;
				var rtoFactor:Float = (_srtt >= 0.16) ? 0.72 : 0.60;
				_ssthresh = Std.int(Math.max(12, Math.round(_cwnd * rtoFactor)));
				_cwnd = Std.int(Math.max(8, _ssthresh));
				_cwndAckAccum = 0;
			}
			for (seg in expired)
			{
				seg.retries++;
				if (seg.retries > 65)
				{
					diagLastErr = 'retransmit_limit (seq=${seg.seq}, ack=$_remoteCumAck)';
					dead = true;
					break;
				}
				seg.sentAt = now;
				seg.dupAcks = 0;
				packetsRetransmitted++;
				toSend.push(seg.pkt);
				if (toSend.length >= 8) break; // always prioritize lowest seq head-of-line packet first
			}
		}
		_mutex.release();

		if (dead)
		{
			close();
			return;
		}
		if (sock != null && remote != null)
		{
			for (p in toSend)
			{
				try { sock.sendTo(p, 0, p.length, remote); } catch (_:Dynamic) {}
			}
		}
	}

	function appendStreamSlice(chunk:Bytes, off:Int, len:Int)
	{
		if (chunk == null || len <= 0) return;
		var needed:Int = _streamLen + len;
		if (needed > _streamBuf.length)
		{
			var newCap:Int = _streamBuf.length * 2;
			while (newCap < needed) newCap *= 2;
			var grown = Bytes.alloc(newCap);
			if (_streamLen > 0) grown.blit(0, _streamBuf, 0, _streamLen);
			_streamBuf = grown;
		}
		_streamBuf.blit(_streamLen, chunk, off, len);
		_streamLen = needed;
	}

	function drainCompletedFrames()
	{
		var consumed = 0;
		while (_streamLen - consumed >= 4)
		{
			var frameLen:Int = readU32BE(_streamBuf, consumed);
			if (frameLen < 0 || frameLen > 2097152) // 2 MB sanity cap
			{
				close();
				return;
			}
			if (_streamLen - consumed < 4 + frameLen) break;
			var frame = _streamBuf.sub(consumed + 4, frameLen);
			consumed += 4 + frameLen;
			if (_onFrame != null)
			{
				try { _onFrame(frame); } catch (_:Dynamic) {}
			}
		}
		if (consumed > 0)
		{
			var rem:Int = _streamLen - consumed;
			if (rem > 0)
			{
				_streamBuf.blit(0, _streamBuf, consumed, rem);
			}
			else if (_streamBuf.length > 262144)
			{
				_streamBuf = Bytes.alloc(65536);
			}
			_streamLen = rem;
		}
	}

	inline function buildHeader(pktType:Int, extraLen:Int):Bytes
	{
		var b = Bytes.alloc(9 + extraLen);
		writeMagicAndToken(b, pktType);
		return b;
	}

	inline function writeMagicAndToken(b:Bytes, pktType:Int)
	{
		b.set(0, 0x55); // 'U'
		b.set(1, 0x50); // 'P'
		b.set(2, 0x32); // '2'
		b.set(3, 0x50); // 'P'
		writeU32BE(b, 4, _token);
		b.set(8, pktType);
	}

	inline function matchesMagicAndToken(b:Bytes):Bool
	{
		return b.get(0) == 0x55 && b.get(1) == 0x50 && b.get(2) == 0x32 && b.get(3) == 0x50
			&& readU32BE(b, 4) == _token;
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
}
#end
