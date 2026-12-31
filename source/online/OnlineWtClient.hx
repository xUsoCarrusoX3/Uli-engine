package online;

/**
 * Optional native WebTransport edge client bridge (`libuli_wt` from `uli-wt`).
 *
 * Activated dynamically only when a server advertises `wtEndpoint` (plus optional
 * `wtTicket` / `wtCertSha256`) and built with `-DULI_WT` (`ULI_WT_DIR` pointing at
 * the `uli-wt` dist folder containing `include/uli_wt.h` and `libuli_wt.a`).
 * Without `-DULI_WT`, compiles as a zero-overhead no-op so Windows/macOS/iOS and
 * standard builds stay completely unaffected.
 */
#if (ULI_WT && cpp && (linux || android || windows))
@:buildXml('
<files id="haxe">
	<compilerflag value="-I${ULI_WT_DIR}/include" />
</files>
<target id="haxe">
	<lib name="${ULI_WT_DIR}/dist/linux-x64/libuli_wt.a" if="linux" />
	<lib name="${ULI_WT_DIR}/dist/windows-x64/uli_wt.lib" if="windows" />
	<lib name="ws2_32.lib" if="windows" />
	<lib name="bcrypt.lib" if="windows" />
	<lib name="userenv.lib" if="windows" />
	<lib name="ntdll.lib" if="windows" />
	<lib name="advapi32.lib" if="windows" />
	<lib name="crypt32.lib" if="windows" />
	<lib name="secur32.lib" if="windows" />
	<lib name="iphlpapi.lib" if="windows" />
	<lib name="${ULI_WT_DIR}/dist/android-arm64-v8a/libuli_wt.a" if="android HXCPP_ARM64" />
	<lib name="${ULI_WT_DIR}/dist/android-armeabi-v7a/libuli_wt.a" if="android HXCPP_ARMV7" />
	<lib name="-ldl" if="linux || android" />
	<lib name="-lpthread" if="linux" />
	<lib name="-lm" if="linux || android" />
	<lib name="-llog" if="android" />
</target>
')
@:include('uli_wt.h')
@:native('void*')
extern class NativeWtHandle {}

@:include('uli_wt.h')
extern class NativeUliWt
{
	@:native('uli_wt_create')
	public static function create(url:cpp.ConstCharStar, origin:cpp.ConstCharStar, ticket:cpp.ConstCharStar, certSha256:cpp.ConstCharStar, skipVerify:Int):cpp.RawPointer<cpp.Void>;
	@:native('uli_wt_state')
	public static function state(h:cpp.RawPointer<cpp.Void>):Int;
	@:native('uli_wt_poll')
	public static function poll(h:cpp.RawPointer<cpp.Void>):Int;
	@:native('uli_wt_event_len')
	public static function eventLen(h:cpp.RawPointer<cpp.Void>):Int;
	@:native('uli_wt_event_read')
	public static function eventRead(h:cpp.RawPointer<cpp.Void>, dst:cpp.RawPointer<cpp.UInt8>, cap:Int):Int;
	@:native('uli_wt_send_datagram')
	public static function sendDatagram(h:cpp.RawPointer<cpp.Void>, data:cpp.RawConstPointer<cpp.UInt8>, len:Int):Int;
	@:native('uli_wt_close')
	public static function close(h:cpp.RawPointer<cpp.Void>, code:Int, reason:cpp.ConstCharStar):Void;
	@:native('uli_wt_destroy')
	public static function destroy(h:cpp.RawPointer<cpp.Void>):Void;
}
#end

class OnlineWtClient
{
	public static var connected(default, null):Bool = false;
	public static var activeEndpoint(default, null):String = '';
	public static var rttMs(default, null):Int = 0;
	public static var onStateChanged:Bool->Void = null;
	public static var onJsonDatagram:Dynamic->Void = null;

	#if (ULI_WT && cpp && (linux || android || windows))
	static var _handle:cpp.RawPointer<cpp.Void> = null;
	static var _activeTicket:String = '';
	static var _activePin:String = '';
	static var _pingTimer:Float = 0.0;
	static var _lastPingAt:Float = 0.0;
	static var _lastPongAt:Float = 0.0;
	static var _pingSeq:Int = 0;
	static var _pendingPings:Map<Int, Float> = new Map();
	static inline final PING_INTERVAL_SEC:Float = 2.0;
	static inline final PING_TIMEOUT_SEC:Float = 6.0;
	#end

	public static function isSupported():Bool
	{
		#if (ULI_WT && cpp && (linux || android || windows))
		return true;
		#else
		return false;
		#end
	}

	public static function connect(endpointUrl:String, ?ticket:String = '', ?certSha256:String = ''):Void
	{
		#if (ULI_WT && cpp && (linux || android || windows))
		var cleanUrl = endpointUrl != null ? StringTools.trim(endpointUrl) : '';
		var cleanTicket = ticket != null ? StringTools.trim(ticket) : '';
		var cleanPin = certSha256 != null ? StringTools.trim(certSha256).toLowerCase() : '';
		if (cleanUrl.length == 0 || !StringTools.startsWith(cleanUrl.toLowerCase(), 'https://'))
		{
			disconnect();
			return;
		}
		if (_handle != null && activeEndpoint == cleanUrl && _activeTicket == cleanTicket && _activePin == cleanPin)
			return;
		disconnect();
		activeEndpoint = cleanUrl;
		_activeTicket = cleanTicket;
		_activePin = cleanPin;
		_pingTimer = 0.0;
		_lastPingAt = 0.0;
		_lastPongAt = 0.0;
		_pendingPings.clear();
		_handle = NativeUliWt.create(cleanUrl, '', cleanTicket, cleanPin, 0);
		#else
		activeEndpoint = '';
		connected = false;
		rttMs = 0;
		#end
	}

	public static function disconnect():Void
	{
		#if (ULI_WT && cpp && (linux || android || windows))
		var wasConn = connected;
		connected = false;
		rttMs = 0;
		activeEndpoint = '';
		_activeTicket = '';
		_activePin = '';
		_pendingPings.clear();
		if (_handle != null)
		{
			NativeUliWt.close(_handle, 0, 'disconnect');
			NativeUliWt.destroy(_handle);
			_handle = null;
		}
		if (wasConn && onStateChanged != null) onStateChanged(false);
		#else
		connected = false;
		rttMs = 0;
		activeEndpoint = '';
		#end
	}

	public static function sendJsonDatagram(obj:Dynamic):Bool
	{
		#if (ULI_WT && cpp && (linux || android || windows))
		if (!connected || _handle == null || obj == null) return false;
		var jsonStr:String = '';
		try
		{
			jsonStr = haxe.Json.stringify(obj);
		}
		catch (_:Dynamic)
		{
			return false;
		}
		if (jsonStr == null || jsonStr.length == 0) return false;
		var raw = haxe.io.Bytes.ofString(jsonStr);
		if (raw.length == 0 || raw.length > 1176) return false;
		var pkt = haxe.io.Bytes.alloc(4 + raw.length);
		pkt.set(0, 'U'.code);
		pkt.set(1, 'L'.code);
		pkt.set(2, 'I'.code);
		pkt.set(3, 'J'.code);
		pkt.blit(4, raw, 0, raw.length);
		return NativeUliWt.sendDatagram(_handle, cpp.Pointer.arrayElem(pkt.getData(), 0).raw, pkt.length) == 0;
		#else
		return false;
		#end
	}

	public static function update(elapsed:Float):Void
	{
		#if (ULI_WT && cpp && (linux || android || windows))
		if (_handle == null) return;
		var ev = 0;
		var guard = 0;
		while (guard++ < 32 && (ev = NativeUliWt.poll(_handle)) != 0)
		{
			switch (ev)
			{
				case 1: // CONNECTED
					connected = true;
					_pingTimer = 0.0;
					if (onStateChanged != null) onStateChanged(true);
				case 2, 6: // DISCONNECTED / ERROR
					var was = connected;
					connected = false;
					rttMs = 0;
					_pendingPings.clear();
					if (was && onStateChanged != null) onStateChanged(false);
				case 3: // DATAGRAM
					var len = NativeUliWt.eventLen(_handle);
					if (len >= 5 && len <= 1400)
					{
						var buf = haxe.io.Bytes.alloc(len);
						var n = NativeUliWt.eventRead(_handle, cpp.Pointer.arrayElem(buf.getData(), 0).raw, len);
						if (n >= 8 && buf.get(0) == 'P'.code && buf.get(1) == 'O'.code && buf.get(2) == 'N'.code && buf.get(3) == 'G'.code)
						{
							var seq = buf.getInt32(4);
							var sent = _pendingPings.get(seq);
							if (sent != null)
							{
								_pendingPings.remove(seq);
								var sample = Std.int(Math.round((haxe.Timer.stamp() - sent) * 1000.0));
								if (sample >= 0 && sample <= 9999)
								{
									rttMs = (rttMs <= 0) ? sample : Std.int(Math.round(rttMs * 0.45 + sample * 0.55));
									_lastPongAt = haxe.Timer.stamp();
								}
							}
						}
						else if (n > 4 && onJsonDatagram != null && buf.get(0) == 'U'.code && buf.get(1) == 'L'.code && buf.get(2) == 'I'.code && buf.get(3) == 'J'.code)
						{
							var parsed:Dynamic = null;
							try
							{
								parsed = haxe.Json.parse(buf.getString(4, n - 4));
							}
							catch (_:Dynamic)
							{
								parsed = null;
							}
							if (parsed != null) onJsonDatagram(parsed);
						}
					}
				default:
			}
		}
		if (connected)
		{
			var now = haxe.Timer.stamp();
			if (_lastPongAt > 0 && (now - _lastPongAt) > PING_TIMEOUT_SEC)
				rttMs = 0;
			_pingTimer -= elapsed;
			if (_pingTimer <= 0.0)
			{
				_pingTimer = PING_INTERVAL_SEC;
				_pingSeq = (_pingSeq + 1) & 0x7FFFFFFF;
				var pkt = haxe.io.Bytes.alloc(8);
				pkt.set(0, 'P'.code);
				pkt.set(1, 'I'.code);
				pkt.set(2, 'N'.code);
				pkt.set(3, 'G'.code);
				pkt.setInt32(4, _pingSeq);
				_pendingPings.set(_pingSeq, now);
				if (_pendingPings.exists(_pingSeq - 8)) _pendingPings.remove(_pingSeq - 8);
				_lastPingAt = now;
				NativeUliWt.sendDatagram(_handle, cpp.Pointer.arrayElem(pkt.getData(), 0).raw, 8);
			}
		}
		#end
	}
}
