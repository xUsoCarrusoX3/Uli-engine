package online;

import haxe.Json;
import haxe.io.Bytes;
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

typedef LanInterfaceInfo =
{
	var ip:String;
	var broadcast:String;
	var iface:String;
	var priority:Int;
}

typedef LanDiscoveredRoom =
{
	var hostIp:String;
	var port:Int;
	var roomId:String;
	var roomName:String;
	var hostName:String;
	var song:String;
	var modFolder:String;
	var playerCount:Int;
	var maxPlayers:Int;
	var inGame:Bool;
	var hasPassword:Bool;
	var syncMode:String;
	var streamOptimized:Bool;
	@:optional var version:String;
	var lastSeenAt:Float;
}

#if cpp
@:build(backend.optimizer.OptimizerBuildMacro.attachNativeXml())
@:headerCode('
extern "C" int ulisegas_get_lan_interfaces(char* outBuf, int outCap);
extern "C" int ulisegas_get_lan_arp_neighbors(char* outBuf, int outCap);
extern "C" int ulisegas_win_lan_firewall_ok();
extern "C" int ulisegas_win_allow_lan_firewall();
')
#end
class LanDiscovery
{
	public static inline final DEFAULT_LAN_PORT:Int = 2567;
	public static inline final DISCOVERY_PORT:Int = 2568;
	public static inline final BEACON_MAGIC:String = 'ULISEGAS_LAN_V1';
	public static inline final PROBE_MAGIC:String = 'ULISEGAS_LAN_DISCOVER';

	public static var onRoomsChanged:Array<LanDiscoveredRoom>->Void = null;

	#if sys
	static var _mainThread:Thread = Thread.current();
	static var _mutex:Mutex = new Mutex();
	static var _stopLock:sys.thread.Lock = new sys.thread.Lock();
	static var _ifaceMutex:Mutex = new Mutex();
	static var _running:Bool = false;
	static var _stopFlag:Bool = false;
	static var _probeRequested:Bool = false;
	static var _sweepRequested:Bool = false;
	static var _discovered:Map<String, LanDiscoveredRoom> = new Map();
	static var _cachedInterfaces:Array<LanInterfaceInfo> = [];
	static var _lastIfaceRefresh:Float = 0;
	static var _cachedArpNeighbors:Array<String> = [];
	static var _lastArpRefresh:Float = 0;
	#if android
	static var _jniMulticastFn:Dynamic = null;
	static var _jniMulticastInit:Bool = false;
	static var _jniGetIfacesFn:Dynamic = null;
	static var _jniGetIfacesInit:Bool = false;
	static var _androidRefreshQueued:Bool = false;
	#end

	static inline function isOnMainThread():Bool
	{
		return _mainThread == null || Thread.current() == _mainThread;
	}
	#end

	#if (windows && cpp)
	@:functionCode('
		char buf[4096];
		int n = ulisegas_get_lan_interfaces(buf, (int)sizeof(buf));
		if (n <= 0) return HX_CSTRING("");
		return String::create(buf, n);
	')
	static function nativeWin32GetInterfacesRaw():String
	{
		return '';
	}

	@:functionCode('
		return ulisegas_win_lan_firewall_ok() != 0;
	')
	static function nativeWin32FirewallOk():Bool
	{
		return true;
	}

	@:functionCode('
		return ulisegas_win_allow_lan_firewall() != 0;
	')
	static function nativeWin32AllowFirewall():Bool
	{
		return false;
	}
	#end

	public static function checkWindowsLanFirewallAsync(onDone:Bool->Void)
	{
		if (onDone == null) return;
		#if (windows && cpp)
		Thread.create(function()
		{
			var ok = false;
			try { ok = nativeWin32FirewallOk(); } catch (_:Dynamic) { ok = false; }
			OnlineManager.runOnMain(function() onDone(ok));
		});
		#else
		onDone(true);
		#end
	}

	public static function requestWindowsLanFirewallAllowAsync(onDone:Bool->Void)
	{
		#if (windows && cpp)
		Thread.create(function()
		{
			var ok = false;
			try { ok = nativeWin32AllowFirewall(); } catch (_:Dynamic) { ok = false; }
			OnlineManager.runOnMain(function()
			{
				if (onDone != null) onDone(ok);
			});
		});
		#else
		if (onDone != null) onDone(true);
		#end
	}

	#if cpp
	@:functionCode('
		char buf[4096];
		int n = ulisegas_get_lan_arp_neighbors(buf, (int)sizeof(buf));
		if (n <= 0) return HX_CSTRING("");
		return String::create(buf, n);
	')
	static function nativeGetArpNeighborsRaw():String
	{
		return '';
	}
	#end

	public static function setAndroidMulticastLock(acquire:Bool)
	{
		#if android
		if (!isOnMainThread())
		{
			OnlineManager.runOnMain(function() setAndroidMulticastLock(acquire));
			return;
		}
		try
		{
			if (!_jniMulticastInit)
			{
				_jniMulticastInit = true;
				_jniMulticastFn = lime.system.JNI.createStaticMethod(
					'com/ulisegas/ulisegasengine/MainActivity',
					'setWifiMulticastLock',
					'(Z)V'
				);
			}
			if (_jniMulticastFn != null) _jniMulticastFn(acquire);
		}
		catch (_:Dynamic) {}
		#end
	}

	#if android
	public static function refreshAndroidInterfacesOnMain()
	{
		_ifaceMutex.acquire();
		_androidRefreshQueued = false;
		_ifaceMutex.release();
		if (isOnMainThread())
			getLocalInterfaces(true);
		else
			OnlineManager.runOnMain(function() getLocalInterfaces(true));
	}
	#end

	public static function getLocalInterfaces(forceRefresh:Bool = false):Array<LanInterfaceInfo>
	{
		#if sys
		var now = Sys.time();
		_ifaceMutex.acquire();
		var cachedSnap:Array<LanInterfaceInfo> = (!forceRefresh && _cachedInterfaces.length > 0 && (now - _lastIfaceRefresh) < 3.0)
			? _cachedInterfaces.copy()
			: null;
		_ifaceMutex.release();
		if (cachedSnap != null)
			return cachedSnap;

		var list:Array<LanInterfaceInfo> = [];
		var seenIps:Map<String, Bool> = new Map();

		inline function addIfValid(ip:String, bcast:String, iface:String, prio:Int)
		{
			if (ip == null) return;
			var cleanIp = ip.trim();
			if (!isValidLanIpv4(cleanIp) || seenIps.exists(cleanIp)) return;
			seenIps.set(cleanIp, true);
			var cleanBcast = (bcast != null && isValidIpv4Format(bcast.trim())) ? bcast.trim() : deriveSlash24Broadcast(cleanIp);
			list.push({
				ip: cleanIp,
				broadcast: cleanBcast,
				iface: iface != null ? iface.trim() : '',
				priority: prio
			});
		}

		#if (windows && cpp)
		try
		{
			var raw:String = nativeWin32GetInterfacesRaw();
			if (raw != null && raw.length > 0)
			{
				for (line in raw.split('\n'))
				{
					var t = line.trim();
					if (t.length == 0) continue;
					var parts = t.split('|');
					if (parts.length >= 3)
					{
						var prio:Null<Int> = Std.parseInt(parts[2]);
						addIfValid(parts[0], parts[1], parts.length >= 4 ? parts[3] : 'net', prio != null ? prio : 50);
					}
				}
			}
		}
		catch (_:Dynamic) {}
		#elseif android
		// never invoke lime.system.JNI.createStaticMethod / FindClass on background threads
		// (ART bootstrap ClassLoader aborts with SIGABRT on non-main native pthreads)
		if (isOnMainThread())
		{
			try
			{
				if (!_jniGetIfacesInit)
				{
					_jniGetIfacesInit = true;
					_jniGetIfacesFn = lime.system.JNI.createStaticMethod(
						'com/ulisegas/ulisegasengine/MainActivity',
						'getLocalLanInterfacesJson',
						'()Ljava/lang/String;'
					);
				}
				if (_jniGetIfacesFn != null)
				{
					var rawJson:String = _jniGetIfacesFn();
					if (rawJson != null && rawJson.length > 2)
					{
						var parsed:Dynamic = Json.parse(rawJson);
						if (Std.isOfType(parsed, Array))
						{
							for (item in (cast parsed : Array<Dynamic>))
							{
								if (item == null) continue;
								var prio:Int = item.priority != null ? Std.int(item.priority) : 50;
								addIfValid(
									item.ip != null ? Std.string(item.ip) : '',
									item.broadcast != null ? Std.string(item.broadcast) : '',
									item.iface != null ? Std.string(item.iface) : 'wlan',
									prio
								);
							}
						}
					}
				}
			}
			catch (_:Dynamic) {}
		}
		else
		{
			// on background threads, reuse cached JNI interfaces and schedule a main-thread refresh if needed
			var shouldQueue = false;
			_ifaceMutex.acquire();
			for (ci in _cachedInterfaces)
				addIfValid(ci.ip, ci.broadcast, ci.iface, ci.priority);
			if (!_androidRefreshQueued && (_cachedInterfaces.length == 0 || forceRefresh || (now - _lastIfaceRefresh) >= 3.0))
			{
				_androidRefreshQueued = true;
				shouldQueue = true;
			}
			_ifaceMutex.release();
			if (shouldQueue)
				OnlineManager.runOnMain(function() refreshAndroidInterfacesOnMain());
		}
		#end

		// universal offline fallback via UDP routing table lookup + Host.localhost
		if (list.length == 0)
		{
			var routed = detectRoutedLocalIp();
			if (routed != null && routed.length > 0)
				addIfValid(routed, deriveSlash24Broadcast(routed), 'default', 60);
		}
		if (list.length == 0)
		{
			try
			{
				var lh = new Host(Host.localhost()).toString();
				addIfValid(lh, deriveSlash24Broadcast(lh), 'host', 40);
			}
			catch (_:Dynamic) {}
		}

		list.sort(function(a, b) return b.priority - a.priority);
		_ifaceMutex.acquire();
		if (list.length > 0 || _cachedInterfaces.length == 0)
		{
			_cachedInterfaces = list;
			_lastIfaceRefresh = now;
		}
		var outCopy = list.copy();
		_ifaceMutex.release();
		return outCopy;
		#else
		return [];
		#end
	}

	public static function getPrimaryLocalIp(forceRefresh:Bool = false):String
	{
		var ifaces = getLocalInterfaces(forceRefresh);
		if (ifaces.length > 0) return ifaces[0].ip;
		return '127.0.0.1';
	}

	public static function isValidIpv4Format(ip:String):Bool
	{
		if (ip == null) return false;
		var parts = ip.trim().split('.');
		if (parts.length != 4) return false;
		for (p in parts)
		{
			if (p.length == 0 || p.length > 3) return false;
			for (i in 0...p.length)
			{
				var c = p.charCodeAt(i);
				if (c < 48 || c > 57) return false;
			}
			var n:Null<Int> = Std.parseInt(p);
			if (n == null || n < 0 || n > 255) return false;
		}
		return true;
	}

	public static function isValidLanIpv4(ip:String):Bool
	{
		if (!isValidIpv4Format(ip)) return false;
		if (ip.startsWith('127.') || ip.startsWith('0.') || ip.startsWith('169.254.')) return false;
		return true;
	}

	public static function deriveSlash24Broadcast(ip:String):String
	{
		if (!isValidIpv4Format(ip)) return '255.255.255.255';
		var parts = ip.split('.');
		return '${parts[0]}.${parts[1]}.${parts[2]}.255';
	}

	public static function deriveSlash24Gateway(ip:String):String
	{
		if (!isValidIpv4Format(ip)) return '';
		var parts = ip.split('.');
		return '${parts[0]}.${parts[1]}.${parts[2]}.1';
	}

	public static function parseLanAddress(raw:String):{host:String, port:Int}
	{
		var s:String = raw != null ? raw.trim() : '';
		if (s.startsWith('ws://')) s = s.substr(5);
		else if (s.startsWith('wss://')) s = s.substr(6);
		else if (s.startsWith('http://')) s = s.substr(7);
		var slashIdx = s.indexOf('/');
		if (slashIdx >= 0) s = s.substr(0, slashIdx);

		var host:String = s;
		var port:Int = DEFAULT_LAN_PORT;
		var colonIdx = s.lastIndexOf(':');
		if (colonIdx > 0)
		{
			var parsedPort:Null<Int> = Std.parseInt(s.substr(colonIdx + 1).trim());
			if (parsedPort != null && parsedPort > 0 && parsedPort <= 65535)
			{
				host = s.substr(0, colonIdx).trim();
				port = parsedPort;
			}
		}
		return {host: host.trim(), port: port};
	}

	#if sys
	public static function makeIpv4Address(ipStr:String, port:Int):Address
	{
		if (ipStr == null || ipStr.trim().length == 0) return null;
		var s = ipStr.trim();
		var addr = new Address();
		addr.port = port;
		if (s == '255.255.255.255')
		{
			addr.host = -1;
			return addr;
		}
		try
		{
			addr.host = new Host(s).ip;
			return addr;
		}
		catch (_:Dynamic)
		{
			return null;
		}
	}

	static function detectRoutedLocalIp():String
	{
		var sock:UdpSocket = null;
		try
		{
			sock = new UdpSocket();
			// UDP connect only queries the OS routing table without sending network traffic
			sock.connect(new Host('192.0.2.1'), 9);
			var local = sock.host();
			var ip = (local != null && local.host != null) ? local.host.toString() : '';
			try { sock.close(); } catch (_:Dynamic) {}
			if (isValidLanIpv4(ip)) return ip;
		}
		catch (_:Dynamic)
		{
			if (sock != null) try { sock.close(); } catch (_:Dynamic) {}
		}
		return '';
	}

	public static function getArpNeighbors(forceRefresh:Bool = false):Array<String>
	{
		#if sys
		var now = Sys.time();
		if (!forceRefresh && _lastArpRefresh > 0 && (now - _lastArpRefresh) < 3.0)
			return _cachedArpNeighbors.copy();

		var list:Array<String> = [];
		var seen:Map<String, Bool> = new Map();
		var selfIps:Map<String, Bool> = new Map();
		for (ifc in getLocalInterfaces(false))
			selfIps.set(ifc.ip, true);

		#if cpp
		try
		{
			var raw = nativeGetArpNeighborsRaw();
			if (raw != null && raw.length > 0)
			{
				for (line in raw.split('\n'))
				{
					var ip = line.trim();
					if (isValidLanIpv4(ip) && !selfIps.exists(ip) && !seen.exists(ip))
					{
						seen.set(ip, true);
						list.push(ip);
					}
				}
			}
		}
		catch (_:Dynamic) {}
		#end

		_cachedArpNeighbors = list;
		_lastArpRefresh = now;
		return list.copy();
		#else
		return [];
		#end
	}

	public static function sendUdpMultiInterface(
		mainSock:UdpSocket,
		data:Bytes,
		destPort:Int,
		includeArp:Bool = true,
		includeSlash24Sweep:Bool = false
	)
	{
		if (data == null || data.length == 0) return;

		var ifaces = getLocalInterfaces(false);
		var directTargets:Array<String> = ['255.255.255.255'];
		var selfIps:Map<String, Bool> = new Map();

		for (ifc in ifaces)
		{
			selfIps.set(ifc.ip, true);
			if (ifc.broadcast != null && ifc.broadcast.length > 0 && !directTargets.contains(ifc.broadcast))
				directTargets.push(ifc.broadcast);
			var gw = deriveSlash24Gateway(ifc.ip);
			if (gw.length > 0 && gw != ifc.ip && !directTargets.contains(gw))
				directTargets.push(gw);
		}

		if (includeArp)
		{
			for (nbIp in getArpNeighbors(false))
			{
				if (!selfIps.exists(nbIp) && !directTargets.contains(nbIp))
					directTargets.push(nbIp);
			}
		}

		if (mainSock != null)
		{
			for (tIp in directTargets)
			{
				var addr = makeIpv4Address(tIp, destPort);
				if (addr == null) continue;
				try { mainSock.sendTo(data, 0, data.length, addr); } catch (_:Dynamic) {}
			}
		}

		// so PCs with VirtualBox/WSL/VPN/Ethernet + wi-Fi always sweep the real Wi-Fi subnet too)
		var alreadySweptPrefix:Map<String, Bool> = new Map();
		var alreadySent:Map<String, Bool> = new Map();
		for (t in directTargets) alreadySent.set(t, true);
		for (sIp in selfIps.keys()) alreadySent.set(sIp, true);
		var sweptSubnets = 0;

		for (ifc in ifaces)
		{
			var ifSock:UdpSocket = null;
			try
			{
				ifSock = new UdpSocket();
				try { ifSock.setBroadcast(true); } catch (_:Dynamic) {}
				ifSock.bind(new Host(ifc.ip), 0);
				ifSock.setBlocking(false);

				if (ifc.broadcast != null && ifc.broadcast.length > 0)
				{
					var bAddr = makeIpv4Address(ifc.broadcast, destPort);
					if (bAddr != null) try { ifSock.sendTo(data, 0, data.length, bAddr); } catch (_:Dynamic) {}
				}
				var gAddr = makeIpv4Address('255.255.255.255', destPort);
				if (gAddr != null) try { ifSock.sendTo(data, 0, data.length, gAddr); } catch (_:Dynamic) {}

				if (includeSlash24Sweep && sweptSubnets < 4)
				{
					var parts = ifc.ip.split('.');
					if (parts.length == 4)
					{
						var prefix = '${parts[0]}.${parts[1]}.${parts[2]}.';
						if (!alreadySweptPrefix.exists(prefix))
						{
							alreadySweptPrefix.set(prefix, true);
							sweptSubnets++;
							for (hostOctet in 1...255)
							{
								var ipStr = prefix + hostOctet;
								if (alreadySent.exists(ipStr)) continue;
								var addr = makeIpv4Address(ipStr, destPort);
								if (addr == null) continue;
								if (mainSock != null)
								{
									try { mainSock.sendTo(data, 0, data.length, addr); } catch (_:Dynamic) {}
								}
								try { ifSock.sendTo(data, 0, data.length, addr); } catch (_:Dynamic) {}
							}
						}
					}
				}
			}
			catch (_:Dynamic) {}
			if (ifSock != null) try { ifSock.close(); } catch (_:Dynamic) {}
		}
	}

	public static function startScanning()
	{
		_mutex.acquire();
		if (_running)
		{
			_probeRequested = true;
			_sweepRequested = true;
			_mutex.release();
			return;
		}
		_running = true;
		_stopFlag = false;
		_probeRequested = true;
		_sweepRequested = true;
		_discovered = new Map();
		_mutex.release();

		setAndroidMulticastLock(true);

		Thread.create(function()
		{
			runScannerLoop();
		});
	}

	public static function stopScanning(waitUntilClosed:Bool = true)
	{
		_mutex.acquire();
		_stopFlag = true;
		var isRun = _running;
		_mutex.release();

		if (waitUntilClosed && isRun)
		{
			while (_stopLock.wait(0.0)) {}
			var deadline = Sys.time() + 0.15;
			while (true)
			{
				_mutex.acquire();
				var stillRun = _running;
				_mutex.release();
				if (!stillRun) break;
				var rem:Float = deadline - Sys.time();
				if (rem <= 0.0) break;
				_stopLock.wait(rem);
			}
		}
		setAndroidMulticastLock(false);
	}

	public static function sendProbeNow()
	{
		_lastIfaceRefresh = 0.0;
		_lastArpRefresh = 0.0;
		_mutex.acquire();
		_probeRequested = true;
		_sweepRequested = true;
		_mutex.release();
	}

	public static function getDiscoveredRooms():Array<LanDiscoveredRoom>
	{
		var out:Array<LanDiscoveredRoom> = [];
		_mutex.acquire();
		for (r in _discovered) out.push(r);
		_mutex.release();
		out.sort(function(a, b)
		{
			if (a.inGame != b.inGame) return a.inGame ? 1 : -1;
			return a.roomName.toLowerCase() < b.roomName.toLowerCase() ? -1 : 1;
		});
		return out;
	}

	static function sendDiscoveryProbes(sock:UdpSocket, includeSlash24Sweep:Bool)
	{
		if (sock == null) return;
		var probeBytes = Bytes.ofString(PROBE_MAGIC);
		var loAddr = makeIpv4Address('127.0.0.1', DISCOVERY_PORT);
		if (loAddr != null) try { sock.sendTo(probeBytes, 0, probeBytes.length, loAddr); } catch (_:Dynamic) {}
		sendUdpMultiInterface(sock, probeBytes, DISCOVERY_PORT, true, includeSlash24Sweep);
	}

	static function runScannerLoop()
	{
		var sock:UdpSocket = null;
		try
		{
			sock = new UdpSocket();
			try { sock.setBroadcast(true); } catch (_:Dynamic) {}
			// fall back to an ephemeral port so active unicast probes still receive direct replies
			try
			{
				sock.bind(new Host('0.0.0.0'), DISCOVERY_PORT);
			}
			catch (_:Dynamic)
			{
				sock.bind(new Host('0.0.0.0'), 0);
			}
			sock.setBlocking(false);
		}
		catch (_:Dynamic)
		{
			if (sock != null) try { sock.close(); } catch (_:Dynamic) {}
			_mutex.acquire();
			_running = false;
			_mutex.release();
			_stopLock.release();
			return;
		}

		var rxBuf = Bytes.alloc(4096);
		var senderAddr = new Address();
		var readArr:Array<Socket> = [sock];
		var lastProbeAt = 0.0;
		var lastSweepAt = 0.0;
		var lastPruneAt = 0.0;

		while (true)
		{
			var shouldStop = false;
			var wantProbe = false;
			var wantSweep = false;
			var knownCount = 0;
			_mutex.acquire();
			shouldStop = _stopFlag;
			if (_probeRequested)
			{
				wantProbe = true;
				_probeRequested = false;
			}
			if (_sweepRequested)
			{
				wantSweep = true;
				_sweepRequested = false;
			}
			for (_ in _discovered) knownCount++;
			_mutex.release();
			if (shouldStop) break;

			var now = Sys.time();
			if (!wantSweep && knownCount == 0 && (now - lastSweepAt) >= 5.5)
				wantSweep = true;

			if (wantProbe || wantSweep || (now - lastProbeAt) >= 2.0)
			{
				lastProbeAt = now;
				if (wantSweep) lastSweepAt = now;
				sendDiscoveryProbes(sock, wantSweep);
			}

			var changed = false;
			try
			{
				var sel = Socket.select(readArr, null, null, 0.025);
				if (sel.read != null && sel.read.length > 0)
				{
					var reads = 0;
					while (reads < 16)
					{
						reads++;
						var n = 0;
						try
						{
							n = sock.readFrom(rxBuf, 0, rxBuf.length, senderAddr);
						}
						catch (err:Error)
						{
							break;
						}
						catch (_:Dynamic)
						{
							break;
						}
						if (n <= 0) break;

						var txt = rxBuf.getString(0, n).trim();
						if (txt.length == 0 || !txt.startsWith('{')) continue;

						try
						{
							var obj:Dynamic = Json.parse(txt);
							if (obj == null || Std.string(obj.magic) != BEACON_MAGIC) continue;
							var proto:Int = obj.protocol != null ? Std.int(obj.protocol) : 0;
							if (proto != OnlineManager.PROTOCOL_VERSION) continue;

							var senderIp = '';
							try { senderIp = senderAddr.getHost().toString(); } catch (_:Dynamic) {}
							var announcedIp:String = obj.hostIp != null ? Std.string(obj.hostIp).trim() : '';
							var effIp:String = isValidIpv4Format(senderIp) && !senderIp.startsWith('0.')
								? senderIp
								: (isValidIpv4Format(announcedIp) ? announcedIp : '');
							if (effIp.length == 0) continue;

							var port:Int = obj.port != null ? Std.int(obj.port) : DEFAULT_LAN_PORT;
							var roomId:String = obj.roomId != null ? Std.string(obj.roomId).trim() : '';
							if (roomId.length == 0) continue;

							var rName:String = obj.roomName != null ? Std.string(obj.roomName) : 'LAN Room';
							var hName:String = obj.hostName != null ? Std.string(obj.hostName) : 'Host';
							// deduplicate across multiple NICs / loopback so 1 hosted room never appears 3 times
							var key = '${roomId.toLowerCase()}:$port:${hName.toLowerCase()}:${rName.toLowerCase()}';
							var entry:LanDiscoveredRoom = {
								hostIp: effIp,
								port: port,
								roomId: roomId,
								roomName: rName,
								hostName: hName,
								song: obj.song != null && Std.string(obj.song).trim().length > 0 ? Std.string(obj.song) : 'No song selected',
								modFolder: obj.modFolder != null ? Std.string(obj.modFolder) : '',
								playerCount: obj.playerCount != null ? Std.int(obj.playerCount) : 1,
								maxPlayers: obj.maxPlayers != null ? Std.int(obj.maxPlayers) : 6,
								inGame: obj.inGame == true,
								hasPassword: obj.hasPassword == true,
								syncMode: obj.syncMode != null ? Std.string(obj.syncMode) : 'song',
								streamOptimized: obj.streamOptimized == true,
								version: obj.version != null ? Std.string(obj.version).trim() : '',
								lastSeenAt: now
							};

							_mutex.acquire();
							var prev = _discovered.get(key);
							// prefer a real LAN IPv4 over loopback or virtual adapter if we already have one
							if (prev != null && prev.hostIp != effIp && isValidLanIpv4(prev.hostIp) && !prev.hostIp.startsWith('127.'))
							{
								var prevIsHome = prev.hostIp.startsWith('192.168.') || prev.hostIp.startsWith('10.');
								var newIsHome = effIp.startsWith('192.168.') || effIp.startsWith('10.');
								if (prevIsHome && !newIsHome)
									entry.hostIp = prev.hostIp;
							}
							_discovered.set(key, entry);
							_mutex.release();

							if (prev == null
								|| prev.roomName != entry.roomName
								|| prev.song != entry.song
								|| prev.playerCount != entry.playerCount
								|| prev.inGame != entry.inGame
								|| prev.hasPassword != entry.hasPassword
								|| prev.version != entry.version)
							{
								changed = true;
							}
						}
						catch (_:Dynamic) {}
					}
				}
			}
			catch (_:Dynamic)
			{
				Sys.sleep(0.05);
			}

			if ((now - lastPruneAt) >= 1.0)
			{
				lastPruneAt = now;
				_mutex.acquire();
				var staleKeys:Array<String> = [];
				for (k => r in _discovered)
				{
					if ((now - r.lastSeenAt) > 5.5)
						staleKeys.push(k);
				}
				for (k in staleKeys)
				{
					_discovered.remove(k);
					changed = true;
				}
				_mutex.release();
			}

			if (changed)
			{
				var snap = getDiscoveredRooms();
				OnlineManager.runOnMain(function()
				{
					if (onRoomsChanged != null) onRoomsChanged(snap);
				});
			}
		}

		try { sock.close(); } catch (_:Dynamic) {}
		_mutex.acquire();
		_running = false;
		_discovered = new Map();
		_mutex.release();
		_stopLock.release();
	}
	#end
}
