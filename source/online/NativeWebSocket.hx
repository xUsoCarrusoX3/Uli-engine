package online;

import haxe.crypto.Base64;
import haxe.io.Bytes;
import haxe.io.BytesBuffer;
import haxe.io.Eof;
import haxe.io.Error;
#if sys
import sys.net.Host;
import sys.net.Socket;
import sys.ssl.Socket as SslSocket;
import sys.thread.Mutex;
import sys.thread.Thread;
#end

using StringTools;

enum WsEvent
{
	WsOpen;
	WsText(msg:String);
	WsBinary(data:Bytes);
	WsError(msg:String);
	WsClose(reason:String);
}

class NativeWebSocket
{
	public var url:String;
	public var isOpen(default, null):Bool = false;
	public var isConnecting(default, null):Bool = false;
	public var lowLatencyMode:Bool = false;

	public var onOpen:Void->Void;
	public var onText:String->Void;
	public var onBinary:Bytes->Void;
	public var onError:String->Void;
	public var onClose:String->Void;

	#if sys
	static inline final MAX_EVENT_QUEUE_BYTES_LOWRAM:Int = 16 * 1024 * 1024;
	static inline final MAX_EVENT_QUEUE_BYTES_NORMAL:Int = 32 * 1024 * 1024;
	static inline final MAX_TX_QUEUE_BYTES_LOWRAM:Int = 16 * 1024 * 1024;
	static inline final MAX_TX_QUEUE_BYTES_NORMAL:Int = 32 * 1024 * 1024;
	static inline final MAX_VOICE_TX_BACKLOG_BYTES:Int = 4 * 1024 * 1024;

	var _txMutex:Mutex = new Mutex();
	var _txQueue:Array<Bytes> = [];
	var _txBytes:Int = 0;
	var _eventMutex:Mutex = new Mutex();
	var _events:Array<WsEvent> = [];
	var _eventsBytes:Int = 0;
	var _closing:Bool = false;
	var _closedNotified:Bool = false;
	var _openFlag:Bool = false;
	var _activeSocket:Socket = null;
	#end

	public function new(url:String)
	{
		this.url = url != null ? url.trim() : '';
	}

	public function connect()
	{
		#if sys
		if (isConnecting || isOpen) return;
		isConnecting = true;
		_closing = false;
		_closedNotified = false;
		_openFlag = false;
		_txMutex.acquire();
		_txQueue = [];
		_txBytes = 0;
		_txMutex.release();
		_eventMutex.acquire();
		_events = [];
		_eventsBytes = 0;
		_eventMutex.release();

		Thread.create(function()
		{
			runWorker();
		});
		#else
		if (onError != null) onError('WebSockets require a sys target.');
		#end
	}

	public function poll()
	{
		#if sys
		var batch:Array<WsEvent> = null;
		_eventMutex.acquire();
		if (_events.length > 0)
		{
			batch = _events;
			_events = [];
			_eventsBytes = 0;
		}
		_eventMutex.release();

		if (batch == null) return;
		for (ev in batch)
		{
			switch (ev)
			{
				case WsOpen:
					isConnecting = false;
					isOpen = true;
					if (onOpen != null) onOpen();
				case WsText(msg):
					if (onText != null) onText(msg);
				case WsBinary(data):
					if (onBinary != null) onBinary(data);
				case WsError(msg):
					if (onError != null) onError(msg);
				case WsClose(reason):
					isConnecting = false;
					isOpen = false;
					if (onClose != null) onClose(reason);
			}
		}
		#end
	}

	public function sendText(text:String):Bool
	{
		#if sys
		if (!_openFlag || _closing) return false;
		enqueueFrame(0x01, Bytes.ofString(text));
		return true;
		#else
		return false;
		#end
	}

	public function sendBinary(data:Bytes):Bool
	{
		#if sys
		if (!_openFlag || _closing || data == null) return false;
		enqueueFrame(0x02, data);
		return true;
		#else
		return false;
		#end
	}

	public function close(reason:String = 'client_close')
	{
		#if sys
		if (_closing) return;
		_closing = true;
		_openFlag = false;
		isConnecting = false;
		isOpen = false;
		// do not call _activeSocket.close from the main thread: on Android/HXCPP
		_activeSocket = null;
		pushCloseOnce(reason);
		#end
	}

	#if sys
	static inline function isLowRamPlatform():Bool
	{
		#if android
		return mobile.StorageUtil.isLowRamDevice();
		#else
		return false;
		#end
	}

	static inline function estimateEventBytes(ev:WsEvent):Int
	{
		return switch (ev)
		{
			case WsText(m): m != null ? (m.length + 32) : 32;
			case WsBinary(d): d != null ? (d.length + 32) : 32;
			case WsError(m): m != null ? (m.length + 32) : 32;
			case WsClose(r): r != null ? (r.length + 32) : 32;
			case WsOpen: 32;
		};
	}

	static inline function isVoiceBinaryBytes(data:Bytes):Bool
	{
		return data != null && data.length > 0 && data.get(0) == 0x56;
	}

	function pushEvent(ev:WsEvent)
	{
		var sz:Int = estimateEventBytes(ev);
		var cap:Int = isLowRamPlatform() ? MAX_EVENT_QUEUE_BYTES_LOWRAM : MAX_EVENT_QUEUE_BYTES_NORMAL;
		_eventMutex.acquire();
		if (_eventsBytes + sz > cap)
		{
			// drop non-critical incoming voice binary frames first so JSON room/match/mod events are never corrupted
			switch (ev)
			{
				case WsBinary(d) if (isVoiceBinaryBytes(d)):
					_eventMutex.release();
					return;
				default:
			}
			var i = 0;
			while (i < _events.length && (_eventsBytes + sz) > cap)
			{
				switch (_events[i])
				{
					case WsBinary(d) if (isVoiceBinaryBytes(d)):
						_eventsBytes -= estimateEventBytes(_events[i]);
						if (_eventsBytes < 0) _eventsBytes = 0;
						_events.splice(i, 1);
					default:
						i++;
				}
			}
			// hard emergency cap (48 MB): drop oldest non-close binary chunk rather than OOM-crashing the process
			if ((_eventsBytes + sz) > (48 * 1024 * 1024))
			{
				var j = 0;
				while (j < _events.length && (_eventsBytes + sz) > (48 * 1024 * 1024))
				{
					switch (_events[j])
					{
						case WsBinary(_):
							_eventsBytes -= estimateEventBytes(_events[j]);
							if (_eventsBytes < 0) _eventsBytes = 0;
							_events.splice(j, 1);
						default:
							j++;
					}
				}
			}
		}
		_events.push(ev);
		_eventsBytes += sz;
		_eventMutex.release();
	}

	function pushCloseOnce(reason:String)
	{
		_eventMutex.acquire();
		if (!_closedNotified)
		{
			_closedNotified = true;
			_events.push(WsClose(reason));
		}
		_eventMutex.release();
	}

	function enqueueFrame(opcode:Int, payload:Bytes)
	{
		var isVoiceFrame = (opcode == 0x02 && isVoiceBinaryBytes(payload));
		var cap:Int = isLowRamPlatform() ? MAX_TX_QUEUE_BYTES_LOWRAM : MAX_TX_QUEUE_BYTES_NORMAL;
		_txMutex.acquire();
		if (isVoiceFrame && _txBytes >= MAX_VOICE_TX_BACKLOG_BYTES)
		{
			_txMutex.release();
			return;
		}
		if (_txBytes > cap && opcode == 0x02)
		{
			// drop stale binary frame under extreme backpressure instead of OOM
			_txMutex.release();
			return;
		}
		_txMutex.release();

		var frame = encodeClientFrame(opcode, payload);
		_txMutex.acquire();
		_txQueue.push(frame);
		_txBytes += frame.length;
		_txMutex.release();
	}

	function hasPendingTx():Bool
	{
		_txMutex.acquire();
		var has = _txQueue.length > 0;
		_txMutex.release();
		return has;
	}

	function drainTxQueue():Array<Bytes>
	{
		var batch:Array<Bytes> = null;
		_txMutex.acquire();
		if (_txQueue.length > 0)
		{
			batch = _txQueue;
			_txQueue = [];
			_txBytes = 0;
		}
		_txMutex.release();
		return batch;
	}

	static function encodeClientFrame(opcode:Int, payload:Bytes):Bytes
	{
		var len:Int = payload != null ? payload.length : 0;
		var headerLen:Int = 2 + (len < 126 ? 0 : (len < 65536 ? 2 : 8)) + 4;
		var frame = Bytes.alloc(headerLen + len);
		var p = 0;

		frame.set(p++, 0x80 | (opcode & 0x0F));
		if (len < 126)
		{
			frame.set(p++, 0x80 | len);
		}
		else if (len < 65536)
		{
			frame.set(p++, 0x80 | 126);
			frame.set(p++, (len >> 8) & 0xFF);
			frame.set(p++, len & 0xFF);
		}
		else
		{
			frame.set(p++, 0x80 | 127);
			frame.set(p++, 0);
			frame.set(p++, 0);
			frame.set(p++, 0);
			frame.set(p++, 0);
			frame.set(p++, (len >>> 24) & 0xFF);
			frame.set(p++, (len >>> 16) & 0xFF);
			frame.set(p++, (len >>> 8) & 0xFF);
			frame.set(p++, len & 0xFF);
		}

		var m0:Int = Std.random(256);
		var m1:Int = Std.random(256);
		var m2:Int = Std.random(256);
		var m3:Int = Std.random(256);
		frame.set(p++, m0);
		frame.set(p++, m1);
		frame.set(p++, m2);
		frame.set(p++, m3);

		var i = 0;
		var end4:Int = len & ~3;
		while (i < end4)
		{
			frame.set(p + i, payload.get(i) ^ m0);
			frame.set(p + i + 1, payload.get(i + 1) ^ m1);
			frame.set(p + i + 2, payload.get(i + 2) ^ m2);
			frame.set(p + i + 3, payload.get(i + 3) ^ m3);
			i += 4;
		}
		while (i < len)
		{
			var maskByte:Int = switch (i & 3)
			{
				case 0: m0;
				case 1: m1;
				case 2: m2;
				default: m3;
			};
			frame.set(p + i, payload.get(i) ^ maskByte);
			i++;
		}
		return frame;
	}

	static function parseUrl(raw:String):{secure:Bool, host:String, port:Int, path:String, hostHeader:String}
	{
		var s = raw.trim();
		var secure = false;
		if (s.startsWith('wss://'))
		{
			secure = true;
			s = s.substr(6);
		}
		else if (s.startsWith('https://'))
		{
			secure = true;
			s = s.substr(8);
		}
		else if (s.startsWith('ws://'))
		{
			secure = false;
			s = s.substr(5);
		}
		else if (s.startsWith('http://'))
		{
			secure = false;
			s = s.substr(7);
		}

		var slashIdx:Int = s.indexOf('/');
		var hostPort:String = slashIdx >= 0 ? s.substr(0, slashIdx) : s;
		var path:String = slashIdx >= 0 ? s.substr(slashIdx) : '/';
		if (path.length == 0) path = '/';

		var host:String = hostPort;
		var port:Int = secure ? 443 : 80;
		var colonIdx:Int = hostPort.lastIndexOf(':');
		if (colonIdx > 0 && hostPort.indexOf(']') < colonIdx)
		{
			var parsedPort:Null<Int> = Std.parseInt(hostPort.substr(colonIdx + 1));
			if (parsedPort != null && parsedPort > 0 && parsedPort <= 65535)
			{
				host = hostPort.substr(0, colonIdx);
				port = parsedPort;
			}
		}

		var defaultPort:Int = secure ? 443 : 80;
		var hostHeader:String = (port == defaultPort) ? host : '$host:$port';
		return {secure: secure, host: host, port: port, path: path, hostHeader: hostHeader};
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

	function runWorker()
	{
		var parsed = parseUrl(url);
		if (parsed.host.length == 0)
		{
			pushEvent(WsError('Invalid server URL.'));
			pushCloseOnce('invalid_url');
			return;
		}

		var sock:Socket = null;
		try
		{
			var hostObj = new Host(parsed.host);
			if (parsed.secure)
			{
				var sslSock = new SslSocket();
				_activeSocket = sslSock;
				sslSock.verifyCert = false;
				sslSock.setHostname(parsed.host);
				sslSock.setTimeout(35.0);
				sslSock.connect(hostObj, parsed.port);
				if (_closing)
				{
					_activeSocket = null;
					try { sslSock.close(); } catch (_:Dynamic) {}
					pushCloseOnce('closed');
					return;
				}
				sslSock.handshake();
				if (_closing)
				{
					_activeSocket = null;
					try { sslSock.close(); } catch (_:Dynamic) {}
					pushCloseOnce('closed');
					return;
				}
				sock = sslSock;
			}
			else
			{
				// (SO_RCVTIMEO/SO_SNDTIMEO do not apply to blocking connect, which otherwise hangs
				var plainSock = new Socket();
				_activeSocket = plainSock;
				plainSock.setBlocking(false);
				plainSock.connect(hostObj, parsed.port);

				var connectDeadline = Sys.time() + 5.0;
				var connectedOk = false;
				var watchArr:Array<Socket> = [plainSock];
				while (!_closing && Sys.time() < connectDeadline)
				{
					var sel = Socket.select(null, watchArr, watchArr, 0.05);
					if (sel.others != null && sel.others.length > 0)
					{
						try { plainSock.close(); } catch (_:Dynamic) {}
						throw 'Connection refused by ${parsed.host}:${parsed.port}';
					}
					if (sel.write != null && sel.write.length > 0)
					{
						// On Linux/Android, a failed non-blocking connect also marks the fd writable;
						// peer calls getpeername which fails unless TCP handshake truly succeeded
						var peerInfo:Dynamic = null;
						try { peerInfo = plainSock.peer(); } catch (_:Dynamic) { peerInfo = null; }
						if (peerInfo == null)
						{
							try { plainSock.close(); } catch (_:Dynamic) {}
							throw 'Connection refused by ${parsed.host}:${parsed.port}';
						}
						connectedOk = true;
						break;
					}
				}

				if (_closing)
				{
					try { plainSock.close(); } catch (_:Dynamic) {}
					pushCloseOnce('closed');
					return;
				}
				if (!connectedOk)
				{
					try { plainSock.close(); } catch (_:Dynamic) {}
					throw 'Cannot reach ${parsed.host}:${parsed.port} (timed out — check Windows Firewall or Wi-Fi).';
				}

				plainSock.setBlocking(true);
				plainSock.setTimeout(6.0);
				sock = plainSock;
			}

			try { sock.setFastSend(true); } catch (_:Dynamic) {}

			var keyBytes = Bytes.alloc(16);
			for (i in 0...16) keyBytes.set(i, Std.random(256));
			var wsKey:String = Base64.encode(keyBytes);

			var req = 'GET ${parsed.path} HTTP/1.1\r\n'
				+ 'Host: ${parsed.hostHeader}\r\n'
				+ 'Upgrade: websocket\r\n'
				+ 'Connection: Upgrade\r\n'
				+ 'Sec-WebSocket-Key: $wsKey\r\n'
				+ 'Sec-WebSocket-Version: 13\r\n'
				+ 'User-Agent: UlisegasEngine/2.1\r\n\r\n';
			var reqBytes = Bytes.ofString(req);
			sock.output.writeFullBytes(reqBytes, 0, reqBytes.length);
			sock.output.flush();

			// use a 128 KB scratch buffer (> max 16 KB TLS record) + O(1) rxHead cursor so multi-frame bursts
			// never perform O(N^2) memmoves after each frame
			var ioBuf = Bytes.alloc(131072);
			var rx = Bytes.alloc(131072);
			var rxHead = 0;
			var rxLen = 0;

			inline function compactRx()
			{
				if (rxHead > 0)
				{
					var rem:Int = rxLen - rxHead;
					if (rem > 0) rx.blit(0, rx, rxHead, rem);
					rxLen = rem;
					rxHead = 0;
				}
			}

			inline function appendRx(src:Bytes, count:Int)
			{
				if (rxHead > 0 && rxLen + count > rx.length)
					compactRx();
				if (rxLen + count > rx.length)
				{
					var newCap = rx.length * 2;
					while (newCap < rxLen + count) newCap *= 2;
					var bigger = Bytes.alloc(newCap);
					if (rxLen > 0) bigger.blit(0, rx, 0, rxLen);
					rx = bigger;
				}
				rx.blit(rxLen, src, 0, count);
				rxLen += count;
			}

			inline function consumeRx(count:Int)
			{
				rxHead += count;
				if (rxHead >= rxLen)
				{
					rxHead = 0;
					rxLen = 0;
					if (rx.length > 262144)
						rx = Bytes.alloc(131072);
				}
			}

			var hdrEnd = -1;
			while (hdrEnd < 0 && !_closing)
			{
				var n = sock.input.readBytes(ioBuf, 0, ioBuf.length);
				if (n <= 0) throw new Eof();
				appendRx(ioBuf, n);
				hdrEnd = findHeaderEnd(rx, rxLen);
				if (hdrEnd < 0 && rxLen > 16384)
					throw 'HTTP upgrade header too large';
			}

			if (_closing)
			{
				try { sock.close(); } catch (_:Dynamic) {}
				pushCloseOnce('closed');
				return;
			}

			var hdrText:String = rx.getString(0, hdrEnd);
			var firstLineEnd:Int = hdrText.indexOf('\r\n');
			var statusLine:String = firstLineEnd > 0 ? hdrText.substr(0, firstLineEnd) : hdrText;
			if (statusLine.indexOf(' 101') < 0)
			{
				try { sock.close(); } catch (_:Dynamic) {}
				pushEvent(WsError('WebSocket upgrade rejected: $statusLine'));
				pushCloseOnce('handshake_failed');
				return;
			}
			consumeRx(hdrEnd);
			if (!parsed.secure)
			{
				try { sock.setTimeout(35.0); } catch (_:Dynamic) {}
			}

			_openFlag = true;
			pushEvent(WsOpen);

			var fragOpcode = 0;
			var fragBuf:BytesBuffer = null;
			var readArr:Array<Socket> = [sock];
			var lastKeepaliveAt = Sys.time();

			while (!_closing)
			{
				var txBatch = drainTxQueue();
				var nowLoop = Sys.time();
				if (txBatch != null)
				{
					lastKeepaliveAt = nowLoop;
					for (frame in txBatch)
					{
						sock.output.writeFullBytes(frame, 0, frame.length);
					}
					sock.output.flush();
				}
				else if ((nowLoop - lastKeepaliveAt) >= 10.0)
				{
					// worker-thread WebSocket ping keepalive so synchronous main-thread loading (Freeplay/mods) never drops WS
					lastKeepaliveAt = nowLoop;
					var kaPing = encodeClientFrame(0x09, Bytes.alloc(0));
					sock.output.writeFullBytes(kaPing, 0, kaPing.length);
					sock.output.flush();
				}

				while ((rxLen - rxHead) >= 2 && !_closing)
				{
					var avail:Int = rxLen - rxHead;
					var b0 = rx.get(rxHead);
					var b1 = rx.get(rxHead + 1);
					var fin = (b0 & 0x80) != 0;
					var opcode:Int = b0 & 0x0F;
					var masked = (b1 & 0x80) != 0;
					var payloadLen:Int = b1 & 0x7F;
					var pos = 2;

					if (payloadLen == 126)
					{
						if (avail < 4) break;
						payloadLen = (rx.get(rxHead + 2) << 8) | rx.get(rxHead + 3);
						pos = 4;
					}
					else if (payloadLen == 127)
					{
						if (avail < 10) break;
						payloadLen = (rx.get(rxHead + 6) << 24) | (rx.get(rxHead + 7) << 16) | (rx.get(rxHead + 8) << 8) | rx.get(rxHead + 9);
						pos = 10;
					}

					if (payloadLen < 0 || payloadLen > 8 * 1024 * 1024)
						throw 'Frame too large: $payloadLen';

					var maskOffset:Int = rxHead + pos;
					if (masked) pos += 4;
					var totalFrameLen:Int = pos + payloadLen;
					if (avail < totalFrameLen) break;

					var payload:Bytes = payloadLen > 0 ? rx.sub(rxHead + pos, payloadLen) : Bytes.alloc(0);
					if (masked && payloadLen > 0)
					{
						var m0 = rx.get(maskOffset);
						var m1 = rx.get(maskOffset + 1);
						var m2 = rx.get(maskOffset + 2);
						var m3 = rx.get(maskOffset + 3);
						for (i in 0...payloadLen)
						{
							var mb = switch (i & 3)
							{
								case 0: m0;
								case 1: m1;
								case 2: m2;
								default: m3;
							};
							payload.set(i, payload.get(i) ^ mb);
						}
					}
					consumeRx(totalFrameLen);

					if (opcode == 0x08)
					{
						_closing = true;
						_openFlag = false;
						try
						{
							var closeFrame = encodeClientFrame(0x08, Bytes.alloc(0));
							sock.output.writeFullBytes(closeFrame, 0, closeFrame.length);
							sock.output.flush();
						}
						catch (_:Dynamic) {}
						break;
					}
					else if (opcode == 0x09) // ping -> reply pong immediately
					{
						var pongFrame = encodeClientFrame(0x0A, payload);
						sock.output.writeFullBytes(pongFrame, 0, pongFrame.length);
						sock.output.flush();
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
							if (opcode == 0x01) pushEvent(WsText(payload.toString()));
							else if (opcode == 0x02) pushEvent(WsBinary(payload));
						}
						else
						{
							fragOpcode = opcode;
							fragBuf = new BytesBuffer();
							fragBuf.addBytes(payload, 0, payload.length);
						}
					}
					else if (fragBuf != null)
					{
						fragBuf.addBytes(payload, 0, payload.length);
						if (fin)
						{
							var combined = fragBuf.getBytes();
							var op = fragOpcode;
							fragBuf = null;
							fragOpcode = 0;
							if (op == 0x01) pushEvent(WsText(combined.toString()));
							else if (op == 0x02) pushEvent(WsBinary(combined));
						}
					}
				}

				if (_closing) break;
				// compact remaining partial frame once per turn instead of after every frame
				if (rxHead > 0 && (rxHead >= 65536 || (rxLen - rxHead) <= 4096))
					compactRx();

				var selTimeout:Float = hasPendingTx() ? 0.0 : (lowLatencyMode ? 0.002 : 0.024);
				var sel = Socket.select(readArr, null, null, selTimeout);
				var readsThisTurn = 0;
				while (sel.read != null && sel.read.length > 0 && !_closing && readsThisTurn < 32)
				{
					var n = 0;
					try
					{
						n = sock.input.readBytes(ioBuf, 0, ioBuf.length);
					}
					catch (err:haxe.io.Error)
					{
						if (err == haxe.io.Error.Blocked)
							break;
						throw err;
					}
					if (n <= 0) throw new Eof();
					appendRx(ioBuf, n);
					readsThisTurn++;
					if ((rxLen - rxHead) > 1024 * 1024 || hasPendingTx()) break;
					sel = Socket.select(readArr, null, null, 0.0);
				}
			}

			// clean close on the same I/O thread
			if (_openFlag)
			{
				_openFlag = false;
				try
				{
					var closeFrame = encodeClientFrame(0x08, Bytes.alloc(0));
					sock.output.writeFullBytes(closeFrame, 0, closeFrame.length);
					sock.output.flush();
				}
				catch (_:Dynamic) {}
			}
			_activeSocket = null;
			try { sock.close(); } catch (_:Dynamic) {}
			pushCloseOnce('closed');
		}
		catch (e:Eof)
		{
			_openFlag = false;
			_activeSocket = null;
			if (sock != null) try { sock.close(); } catch (_:Dynamic) {}
			pushCloseOnce('disconnected');
		}
		catch (e:Dynamic)
		{
			_openFlag = false;
			_activeSocket = null;
			if (sock != null) try { sock.close(); } catch (_:Dynamic) {}
			if (!_closing)
				pushEvent(WsError(Std.string(e)));
			pushCloseOnce('error');
		}
	}
	#end
}
