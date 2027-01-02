package online;

import backend.ClientPrefs;
import backend.StageAssetPicker;
import flixel.FlxCamera;
import flixel.FlxG;
import flixel.FlxSprite;
import flixel.graphics.FlxGraphic;
import haxe.crypto.Base64;
import haxe.io.Bytes;
import haxe.io.BytesBuffer;
import openfl.display.BitmapData;
import openfl.display.JPEGEncoderOptions;
import openfl.display.Shape;
import openfl.geom.Matrix;
import openfl.utils.ByteArray;
#if sys
import sys.FileSystem;
import sys.io.File;
import sys.net.Host;
import sys.net.Socket;
import sys.ssl.Socket as SslSocket;
import sys.thread.Mutex;
import sys.thread.Thread;
#end

using StringTools;

private typedef AvatarReadyItem =
{
	var key:String;
	var diskPath:String;
	var bytes:Bytes;
}

class OnlineAvatarManager
{
	public static inline final TARGET_SIZE:Int = 128;
	public static inline final MAX_UPLOAD_BYTES:Int = 16000;
	public static inline final MAX_EVIDENCE_UPLOAD_BYTES:Int = 44000; // extreme-compressed report skin preview (<= 43 KB)
	static inline final MAX_MEM_BITMAPS:Int = 48;
	static inline final MAX_GFX_CACHE:Int = 80;
	static inline final MAX_CONCURRENT_FETCH:Int = 4;

	public static var version:Int = 0;

	static var _memBitmaps:Map<String, BitmapData> = new Map();
	static var _memOrder:Array<String> = [];
	static var _failedKeys:Map<String, Float> = new Map();

	static function markAvatarFailed(key:String)
	{
		var now:Float = haxe.Timer.stamp();
		_failedKeys.set(key, now);
		if (Lambda.count(_failedKeys) > 256)
		{
			var expired:Array<String> = [];
			for (k => ts in _failedKeys)
			{
				if ((now - ts) > 300.0) expired.push(k);
			}
			for (k in expired) _failedKeys.remove(k);
			if (Lambda.count(_failedKeys) > 256) _failedKeys.clear();
		}
	}
	static var _inFlight:Map<String, Bool> = new Map();
	static var _activeFetches:Int = 0;

	static var _gfxCache:Map<String, FlxGraphic> = new Map();
	static var _gfxOrder:Array<String> = [];

	static var _localPreviewBmp:BitmapData = null;
	static var _localPreviewUser:String = '';

	#if sys
	static var _mutex:Mutex = new Mutex();
	static var _readyQueue:Array<AvatarReadyItem> = [];
	#end

	#if android
	static var _awaitingAndroidPick:Bool = false;
	static var _androidPickCb:Bool->String->Void = null;
	#end

	public static function clearRuntimeCaches()
	{
		for (k in _gfxCache.keys())
		{
			var g = _gfxCache.get(k);
			if (g != null)
			{
				try
				{
					g.persist = false;
					g.destroyOnNoUse = true;
					FlxG.bitmap.remove(g);
					backend.Paths.destroyGraphic(g);
				}
				catch (_:Dynamic) {}
			}
		}
		_gfxCache.clear();
		_gfxOrder = [];
		for (k in _memBitmaps.keys())
		{
			var bmp = _memBitmaps.get(k);
			if (bmp != null)
				try { backend.Paths.disposeBitmapData(bmp); } catch (_:Dynamic) {}
		}
		_memBitmaps.clear();
		_memOrder = [];
		if (_localPreviewBmp != null)
		{
			try { backend.Paths.disposeBitmapData(_localPreviewBmp); } catch (_:Dynamic) {}
			_localPreviewBmp = null;
			_localPreviewUser = '';
		}
	}

	static function sanitizeUser(raw:String):String
	{
		if (raw == null) return '';
		var s = raw.trim();
		while (s.startsWith('@') || s.startsWith('~')) s = s.substr(1).trim();
		return s.toLowerCase();
	}

	static function makeKey(userLower:String, hash:String, pending:Bool):String
	{
		return (pending ? 'pend:' : 'pub:') + userLower + ':' + hash;
	}

	static function getDiskCacheDir():String
	{
		#if sys
		var dir = mobile.StorageUtil.getModsCacheDirectory() + '.avatars';
		try
		{
			if (!FileSystem.exists(dir)) FileSystem.createDirectory(dir);
		}
		catch (_:Dynamic) {}
		return dir;
		#else
		return '';
		#end
	}

	static function getDiskPath(userLower:String, hash:String, pending:Bool):String
	{
		var safeU = ~/[^a-z0-9_.-]/g.replace(userLower, '_');
		var safeH = ~/[^a-f0-9]/gi.replace(hash, '');
		return getDiskCacheDir() + '/' + (pending ? 'p_' : 'a_') + safeU + '_' + safeH + '.bin';
	}

	static function storeMemBitmap(key:String, bmp:BitmapData)
	{
		if (bmp == null) return;
		if (_memBitmaps.exists(key))
		{
			_memOrder.remove(key);
		}
		_memBitmaps.set(key, bmp);
		_memOrder.push(key);
		while (_memOrder.length > MAX_MEM_BITMAPS)
		{
			var oldKey = _memOrder.shift();
			var oldBmp = _memBitmaps.get(oldKey);
			_memBitmaps.remove(oldKey);
			if (oldBmp != null && oldBmp != bmp)
			{
				try { oldBmp.dispose(); } catch (_:Dynamic) {}
			}
		}
	}

	public static function getLocalPreview(username:String):BitmapData
	{
		var u = sanitizeUser(username);
		if (u.length > 0 && u == _localPreviewUser && _localPreviewBmp != null)
		{
			try
			{
				if (_localPreviewBmp.width > 0) return _localPreviewBmp;
			}
			catch (_:Dynamic) {}
		}
		return null;
	}

	public static function clearLocalPreview()
	{
		if (_localPreviewBmp != null)
		{
			try { _localPreviewBmp.dispose(); } catch (_:Dynamic) {}
			_localPreviewBmp = null;
		}
		_localPreviewUser = '';
	}

	public static function pickAndUploadAvatar(?onStatus:Bool->String->Void)
	{
		if (!OnlineManager.isLoggedIn())
		{
			if (onStatus != null) onStatus(false, 'Sign in first to set a profile photo.');
			return;
		}
		#if android
		_awaitingAndroidPick = true;
		_androidPickCb = onStatus;
		#end
		StageAssetPicker.startPicker('image', 'Select Profile Photo (PNG / JPG)', function(path:String)
		{
			#if android
			_awaitingAndroidPick = false;
			_androidPickCb = null;
			#end
			processAndUploadFile(path, onStatus);
		}, function()
		{
			#if android
			_awaitingAndroidPick = false;
			_androidPickCb = null;
			#end
		}, function(err:String)
		{
			#if android
			_awaitingAndroidPick = false;
			_androidPickCb = null;
			#end
			if (onStatus != null) onStatus(false, err != null ? err : 'Could not open image picker.');
		});
	}

	public static function processAndUploadFile(path:String, ?onStatus:Bool->String->Void)
	{
		#if sys
		if (path == null || path.trim().length == 0 || !FileSystem.exists(path))
		{
			if (onStatus != null) onStatus(false, 'Selected image file was not found.');
			return;
		}
		try
		{
			var src:BitmapData = BitmapData.fromFile(path);
			if (src == null || src.width < 16 || src.height < 16)
			{
				if (src != null) try { src.dispose(); } catch (_:Dynamic) {}
				if (onStatus != null) onStatus(false, 'Could not decode image (use PNG or JPG).');
				return;
			}

			var encoded:Bytes = null;
			var finalBmp:BitmapData = null;
			var sizes:Array<Int> = [TARGET_SIZE, 96];
			var qualities:Array<Int> = [82, 72, 62, 52, 42, 32];

			for (sz in sizes)
			{
				var sq = buildCenterCroppedSquare(src, sz);
				for (q in qualities)
				{
					var ba:ByteArray = sq.encode(sq.rect, new JPEGEncoderOptions(q));
					if (ba != null && ba.length > 0 && ba.length <= MAX_UPLOAD_BYTES)
					{
						var b:Bytes = ba;
						encoded = b;
						finalBmp = sq;
						break;
					}
				}
				if (encoded != null) break;
				try { sq.dispose(); } catch (_:Dynamic) {}
			}

			try { src.dispose(); } catch (_:Dynamic) {}

			if (encoded == null || finalBmp == null)
			{
				if (onStatus != null) onStatus(false, 'Image could not be compressed under 16 KB.');
				return;
			}

			clearLocalPreview();
			_localPreviewBmp = finalBmp;
			_localPreviewUser = (OnlineManager.account != null) ? sanitizeUser(OnlineManager.account.username) : '';
			version++;

			var b64:String = Base64.encode(encoded);
			if (onStatus != null) onStatus(true, 'Uploading photo (${Math.round(encoded.length / 102.4) / 10.0} KB)...');
			OnlineManager.uploadAvatar(b64, 'image/jpeg');
		}
		catch (e:Dynamic)
		{
			if (onStatus != null) onStatus(false, 'Failed processing image: $e');
		}
		#else
		if (onStatus != null) onStatus(false, 'Profile photos are not supported on this platform.');
		#end
	}

	static function buildCenterCroppedSquare(src:BitmapData, size:Int):BitmapData
	{
		var out = new BitmapData(size, size, false, 0xFF0E1220);
		var side = Math.min(src.width, src.height);
		var sx = (src.width - side) * 0.5;
		var sy = (src.height - side) * 0.5;
		var sc = size / side;
		var mat = new Matrix();
		mat.translate(-sx, -sy);
		mat.scale(sc, sc);
		out.draw(src, mat, null, null, null, true);
		return out;
	}

	public static function buildExtremeSkinEvidenceBase64(skinId:String):String
	{
		#if sys
		if (skinId == null || skinId.trim().length == 0) return '';
		var clean = skinId.trim();
		if (clean.toLowerCase() == 'bf' || clean.toLowerCase() == 'default') return '';
		var srcBmp:BitmapData = null;
		try
		{
			var enabledMods:Array<String> = #if MODS_ALLOWED backend.Mods.parseList().enabled.copy() #else [] #end;
			var pre = OnlineCharPreviewUtil.preDecodeSkinImageOffThread(clean, enabledMods);
			if (pre == null || pre.image == null || pre.image.width < 8 || pre.image.height < 8)
				return '';
			srcBmp = BitmapData.fromImage(pre.image);
			if (srcBmp == null || srcBmp.width < 8 || srcBmp.height < 8)
			{
				if (srcBmp != null) try { srcBmp.dispose(); } catch (_:Dynamic) {}
				return '';
			}

			var maxDims:Array<Int> = [384, 300, 224, 160];
			var qualities:Array<Int> = [58, 46, 36, 26, 18, 14];
			var encoded:Bytes = null;

			for (maxDim in maxDims)
			{
				var scale = Math.min(1.0, Math.min(maxDim / srcBmp.width, maxDim / srcBmp.height));
				var tw = Std.int(Math.max(32, Math.round(srcBmp.width * scale)));
				var th = Std.int(Math.max(32, Math.round(srcBmp.height * scale)));
				var out = new BitmapData(tw, th, false, 0xFF0B101E);
				var mat = new Matrix();
				mat.scale(tw / srcBmp.width, th / srcBmp.height);
				out.draw(srcBmp, mat, null, null, null, true);
				for (q in qualities)
				{
					var ba:ByteArray = out.encode(out.rect, new JPEGEncoderOptions(q));
					if (ba != null && ba.length > 0 && ba.length <= MAX_EVIDENCE_UPLOAD_BYTES)
					{
						var b:Bytes = ba;
						encoded = b;
						break;
					}
				}
				try { out.dispose(); } catch (_:Dynamic) {}
				if (encoded != null) break;
			}
			try { srcBmp.dispose(); } catch (_:Dynamic) {}
			return encoded != null ? Base64.encode(encoded) : '';
		}
		catch (_:Dynamic)
		{
			if (srcBmp != null) try { srcBmp.dispose(); } catch (_:Dynamic) {}
			return '';
		}
		#else
		return '';
		#end
	}

	public static function getCustomUrlBitmap(cacheId:String, relPath:String, hash:String):BitmapData
	{
		var cid = (cacheId != null) ? cacheId.trim() : '';
		var pUrl = (relPath != null) ? relPath.trim() : '';
		var h = (hash != null) ? hash.trim() : '';
		if (cid.length == 0 || pUrl.length == 0 || h.length == 0) return null;
		if (OnlineManager.isLanMode) return null;

		var key = 'url:' + OnlineManager.getServerUrl().trim().toLowerCase() + ':' + cid + ':' + h;
		var cached = _memBitmaps.get(key);
		if (cached != null)
		{
			try { if (cached.width > 0) return cached; } catch (_:Dynamic) {}
			_memBitmaps.remove(key);
		}

		#if sys
		var lastFail = _failedKeys.get(key);
		if (lastFail != null && (haxe.Timer.stamp() - lastFail) < 15.0)
			return null;
		if (_inFlight.exists(key) || _activeFetches >= MAX_CONCURRENT_FETCH)
			return null;

		var srv = resolveServerHttpTarget();
		if (srv == null) return null;

		var diskPath = getDiskCacheDir() + '/u_' + haxe.crypto.Md5.encode(srv.host.toLowerCase() + ':' + srv.port + '|' + pUrl + '|' + h) + '.bin';
		if (diskPath.length > 0 && FileSystem.exists(diskPath))
		{
			try
			{
				var raw = File.getBytes(diskPath);
				if (raw != null && raw.length >= 64)
				{
					var bmp = BitmapData.fromBytes(ByteArray.fromBytes(raw));
					if (bmp != null && bmp.width > 0)
					{
						storeMemBitmap(key, bmp);
						return bmp;
					}
				}
			}
			catch (_:Dynamic) {}
		}

		var tok:String = OnlineManager.getSavedAuthToken();
		if (tok == null) tok = '';
		var sep = (pUrl.indexOf('?') >= 0) ? '&' : '?';
		var fullPath = pUrl + sep + 'token=' + StringTools.urlEncode(tok) + '&v=' + StringTools.urlEncode(h);

		_inFlight.set(key, true);
		_activeFetches++;
		Thread.create(function()
		{
			var got:Bytes = null;
			try { got = fetchHttpBytes(srv.host, srv.port, srv.useTls, fullPath); }
			catch (_:Dynamic) { got = null; }
			_mutex.acquire();
			_readyQueue.push({key: key, diskPath: diskPath, bytes: got});
			_mutex.release();
		});
		#end
		return null;
	}

	public static function getBitmap(username:String, hash:String, pending:Bool = false):BitmapData
	{
		var u = sanitizeUser(username);
		var h = (hash != null) ? hash.trim() : '';
		if (u.length == 0 || h.length == 0) return null;
		if (OnlineManager.isLanMode) return null;

		var key = makeKey(u, h, pending);
		var cached = _memBitmaps.get(key);
		if (cached != null)
		{
			try
			{
				if (cached.width > 0) return cached;
			}
			catch (_:Dynamic) {}
			_memBitmaps.remove(key);
		}

		#if sys
		var diskPath = getDiskPath(u, h, pending);
		if (!pending && diskPath.length > 0 && FileSystem.exists(diskPath))
		{
			try
			{
				var raw = File.getBytes(diskPath);
				if (raw != null && raw.length >= 64)
				{
					var bmp = BitmapData.fromBytes(ByteArray.fromBytes(raw));
					if (bmp != null && bmp.width > 0)
					{
						storeMemBitmap(key, bmp);
						return bmp;
					}
				}
			}
			catch (_:Dynamic) {}
		}

		var lastFail = _failedKeys.get(key);
		if (lastFail != null && (haxe.Timer.stamp() - lastFail) < 20.0)
			return null;

		if (_inFlight.exists(key) || _activeFetches >= MAX_CONCURRENT_FETCH)
			return null;

		var srv = resolveServerHttpTarget();
		if (srv == null) return null;

		var pathUrl:String = online.OnlineServerExt.resolveAvatarPath(u, h, pending);
		if (pathUrl == null || pathUrl.trim().length == 0)
		{
			pathUrl = pending
				? ('/api/avatar/' + StringTools.urlEncode(u) + '?pending=1&token=' + StringTools.urlEncode(ClientPrefs.data.onlineAuthToken != null ? ClientPrefs.data.onlineAuthToken : '') + '&v=' + StringTools.urlEncode(h))
				: ('/api/avatar/' + StringTools.urlEncode(u) + '?v=' + StringTools.urlEncode(h));
		}

		_inFlight.set(key, true);
		_activeFetches++;

		Thread.create(function()
		{
			var got:Bytes = null;
			try
			{
				got = fetchHttpBytes(srv.host, srv.port, srv.useTls, pathUrl);
			}
			catch (_:Dynamic)
			{
				got = null;
			}
			_mutex.acquire();
			_readyQueue.push({key: key, diskPath: pending ? '' : diskPath, bytes: got});
			_mutex.release();
		});
		#end

		return null;
	}

	public static function poll()
	{
		#if android
		if (_awaitingAndroidPick)
		{
			var res = StageAssetPicker.pollAndroidPicker();
			if (res.path != null && res.path.length > 0)
			{
				var cb = _androidPickCb;
				_awaitingAndroidPick = false;
				_androidPickCb = null;
				processAndUploadFile(res.path, cb);
			}
			else if (res.cancelled)
			{
				_awaitingAndroidPick = false;
				_androidPickCb = null;
			}
			else if (res.error != null && res.error.length > 0)
			{
				var cb = _androidPickCb;
				_awaitingAndroidPick = false;
				_androidPickCb = null;
				if (cb != null) cb(false, res.error);
			}
		}
		#end

		#if sys
		var drained:Array<AvatarReadyItem> = null;
		_mutex.acquire();
		if (_readyQueue.length > 0)
		{
			drained = _readyQueue;
			_readyQueue = [];
		}
		_mutex.release();

		if (drained != null)
		{
			var anyLoaded = false;
			for (item in drained)
			{
				_inFlight.remove(item.key);
				if (_activeFetches > 0) _activeFetches--;
				if (item.bytes != null && item.bytes.length >= 64)
				{
					try
					{
						var bmp = BitmapData.fromBytes(ByteArray.fromBytes(item.bytes));
						if (bmp != null && bmp.width > 0)
						{
							storeMemBitmap(item.key, bmp);
							_failedKeys.remove(item.key);
							anyLoaded = true;
							if (item.diskPath != null && item.diskPath.length > 0)
							{
								try { File.saveBytes(item.diskPath, item.bytes); } catch (_:Dynamic) {}
							}
						}
						else
						{
							markAvatarFailed(item.key);
						}
					}
					catch (_:Dynamic)
					{
						markAvatarFailed(item.key);
					}
				}
				else
				{
					markAvatarFailed(item.key);
				}
			}
			if (anyLoaded) version++;
		}
		#end
	}

	#if sys
	static function resolveServerHttpTarget():{host:String, port:Int, useTls:Bool}
	{
		var raw:String = OnlineManager.getServerUrl();
		if (raw == null || raw.trim().length == 0) return null;
		var u = raw.trim();
		var useTls = !(u.startsWith('ws://') || u.startsWith('http://'));
		var idx = u.indexOf('://');
		if (idx >= 0) u = u.substr(idx + 3);
		var slash = u.indexOf('/');
		if (slash >= 0) u = u.substr(0, slash);
		var port:Int = useTls ? 443 : 80;
		var host:String = u;
		var colon = u.indexOf(':');
		if (colon >= 0)
		{
			host = u.substr(0, colon).trim();
			var p = Std.parseInt(u.substr(colon + 1));
			if (p != null && p > 0 && p <= 65535) port = p;
		}
		if (host.length == 0) return null;
		return {host: host, port: port, useTls: useTls};
	}

	static function fetchHttpBytes(host:String, port:Int, useTls:Bool, pathUrl:String):Bytes
	{
		var sock:Socket = null;
		try
		{
			if (useTls)
			{
				var ssl = new SslSocket();
				ssl.verifyCert = false;
				ssl.setHostname(host);
				ssl.setTimeout(6.0);
				ssl.connect(new Host(host), port);
				ssl.handshake();
				sock = ssl;
			}
			else
			{
				sock = new Socket();
				sock.setTimeout(6.0);
				sock.connect(new Host(host), port);
			}

			var hostHdr = ((useTls && port == 443) || (!useTls && port == 80)) ? host : ('$host:$port');
			var req = 'GET $pathUrl HTTP/1.1\r\n'
				+ 'Host: $hostHdr\r\n'
				+ 'User-Agent: UliEngineAvatar/4.5\r\n'
				+ 'Connection: close\r\n\r\n';
			var reqBytes = Bytes.ofString(req);
			sock.output.writeFullBytes(reqBytes, 0, reqBytes.length);
			sock.output.flush();

			var buf = new BytesBuffer();
			var chunk = Bytes.alloc(4096);
			try
			{
				while (true)
				{
					var n = sock.input.readBytes(chunk, 0, chunk.length);
					if (n <= 0) break;
					buf.addBytes(chunk, 0, n);
					if (buf.length > 32768) break;
				}
			}
			catch (_:Dynamic) {}
			try { sock.close(); } catch (_:Dynamic) {}

			var full = buf.getBytes();
			var sepIdx = findHeaderEnd(full);
			if (sepIdx < 0) return null;
			var hdrStr = full.sub(0, sepIdx).toString();
			var firstNl = hdrStr.indexOf('\r\n');
			var statusLine = firstNl >= 0 ? hdrStr.substr(0, firstNl) : hdrStr;
			if (statusLine.indexOf(' 200 ') < 0) return null;

			var body = full.sub(sepIdx + 4, full.length - (sepIdx + 4));
			if (hdrStr.toLowerCase().indexOf('transfer-encoding: chunked') >= 0)
				body = decodeChunkedBody(body);
			if (body == null || body.length < 64 || body.length > 20480) return null;
			return body;
		}
		catch (_:Dynamic)
		{
			if (sock != null) try { sock.close(); } catch (_:Dynamic) {}
			return null;
		}
	}

	static function findHeaderEnd(b:Bytes):Int
	{
		var lim = b.length - 3;
		for (i in 0...lim)
		{
			if (b.get(i) == 13 && b.get(i + 1) == 10 && b.get(i + 2) == 13 && b.get(i + 3) == 10)
				return i;
		}
		return -1;
	}

	static function decodeChunkedBody(raw:Bytes):Bytes
	{
		var out = new BytesBuffer();
		var pos = 0;
		var len:Int = raw.length;
		while (pos < len)
		{
			var crlf = -1;
			var i = pos;
			while (i + 1 < len)
			{
				if (raw.get(i) == 13 && raw.get(i + 1) == 10)
				{
					crlf = i;
					break;
				}
				i++;
			}
			if (crlf < 0) break;
			var szStr = raw.sub(pos, crlf - pos).toString().trim();
			var semi = szStr.indexOf(';');
			if (semi >= 0) szStr = szStr.substr(0, semi).trim();
			var cSize = Std.parseInt('0x' + szStr);
			if (cSize == null || cSize <= 0) break;
			var dataStart = crlf + 2;
			if (dataStart + cSize > len) break;
			out.addBytes(raw, dataStart, cSize);
			pos = dataStart + cSize + 2;
		}
		return out.getBytes();
	}
	#end

	// Uli engine original app-Icon squircle rendering (2x supersampled)

	static function fetchGfx(key:String):FlxGraphic
	{
		var g = _gfxCache.get(key);
		if (g != null && !g.isDestroyed && g.bitmap != null)
		{
			@:privateAccess
			if (g.bitmap.__isValid) return g;
		}
		if (g != null)
		{
			_gfxCache.remove(key);
			_gfxOrder.remove(key);
		}
		return null;
	}

	static function storeGfx(key:String, bmp:BitmapData):FlxGraphic
	{
		var g = FlxGraphic.fromBitmapData(bmp, false, key, false);
		g.persist = true;
		g.destroyOnNoUse = false;
		_gfxCache.set(key, g);
		_gfxOrder.push(key);
		while (_gfxOrder.length > MAX_GFX_CACHE)
		{
			var oldKey = _gfxOrder.shift();
			var oldG = _gfxCache.get(oldKey);
			_gfxCache.remove(oldKey);
			if (oldG != null && oldG != g)
			{
				try
				{
					oldG.persist = false;
					oldG.destroyOnNoUse = true;
					FlxG.bitmap.remove(oldG);
				}
				catch (_:Dynamic) {}
			}
		}
		return g;
	}

	public static function makeSquircleFrame(cx:Float, cy:Float, size:Int, borderCol:Int, fillCol:Int = 0xFF0E1220, ?cam:FlxCamera):FlxSprite
	{
		var key = 'uli_sqframe2_${size}_${borderCol}_${fillCol}';
		var g = fetchGfx(key);
		if (g == null)
		{
			var hi:Int = size * 2;
			var bmp = new BitmapData(hi, hi, true, 0x00000000);
			var sh = new Shape();
			var gfx = sh.graphics;
			var pad = 0.75;
			var innerS = Math.max(4.0, size - pad * 2.0);
			var rad = Math.max(5.0, innerS * 0.24);

			gfx.lineStyle(1.15, borderCol & 0xFFFFFF, 0.36);
			gfx.beginFill(fillCol & 0xFFFFFF, 0.92);
			gfx.drawRoundRect(pad, pad, innerS, innerS, rad * 2.0, rad * 2.0);
			gfx.endFill();

			var mat = new Matrix();
			mat.scale(2.0, 2.0);
			bmp.draw(sh, mat, null, null, null, true);
			g = storeGfx(key, bmp);
		}
		var s = new FlxSprite(Math.round(cx - size * 0.5), Math.round(cy - size * 0.5));
		s.loadGraphic(g);
		s.antialiasing = true;
		s.origin.set(0, 0);
		s.scale.set(0.5, 0.5);
		s.width = size;
		s.height = size;
		s.active = false;
		s.scrollFactor.set();
		if (cam != null) s.cameras = [cam];
		return s;
	}

	public static function makeSquirclePhotoSprite(cx:Float, cy:Float, size:Int, photoBmp:BitmapData, cacheTag:String, borderCol:Int, fillCol:Int = 0xFF0E1220, ?cam:FlxCamera):FlxSprite
	{
		if (photoBmp == null)
			return makeSquircleFrame(cx, cy, size, borderCol, fillCol, cam);

		var key = 'uli_sqphoto2_${cacheTag}_${size}';
		var g = fetchGfx(key);
		if (g == null)
		{
			var hi:Int = size * 2;
			var bmp = new BitmapData(hi, hi, true, 0x00000000);
			var sh = new Shape();
			var gfx = sh.graphics;
			var pad = 0.5;
			var drawS = Math.max(4.0, size - pad * 2.0);
			var rad = Math.max(5.0, drawS * 0.24);

			var fillMat = new Matrix();
			fillMat.scale(drawS / Math.max(1, photoBmp.width), drawS / Math.max(1, photoBmp.height));
			fillMat.translate(pad, pad);
			gfx.beginBitmapFill(photoBmp, fillMat, false, true);
			gfx.drawRoundRect(pad, pad, drawS, drawS, rad * 2.0, rad * 2.0);
			gfx.endFill();

			// ultra-subtle inner glass edge sheen
			gfx.lineStyle(1.0, 0xFFFFFF, 0.16);
			gfx.drawRoundRect(pad + 0.5, pad + 0.5, Math.max(2.0, drawS - 1.0), Math.max(2.0, drawS - 1.0), Math.max(4.0, (rad - 0.4) * 2.0), Math.max(4.0, (rad - 0.4) * 2.0));

			var mat = new Matrix();
			mat.scale(2.0, 2.0);
			bmp.draw(sh, mat, null, null, null, true);
			g = storeGfx(key, bmp);
		}
		var s = new FlxSprite(Math.round(cx - size * 0.5), Math.round(cy - size * 0.5));
		s.loadGraphic(g);
		s.antialiasing = true;
		s.origin.set(0, 0);
		s.scale.set(0.5, 0.5);
		s.width = size;
		s.height = size;
		s.active = false;
		s.scrollFactor.set();
		if (cam != null) s.cameras = [cam];
		return s;
	}

	static final MIUIX_INITIAL_PALETTE:Array<Int> = [
		0xFF3B82F6, // MIUI blue
		0xFF6366F1, // indigo
		0xFF8B5CF6, // violet
		0xFFEC4899, // pink
		0xFFF43F5E, // coral red
		0xFFF59E0B, // amber
		0xFF10B981, // emerald
		0xFF14B8A6, // teal
		0xFF0EA5E9  // sky
	];

	public static function pickMiuixInitialColor(seed:String):Int
	{
		if (seed == null || seed.length == 0) return MIUIX_INITIAL_PALETTE[0];
		var s = seed.trim().toLowerCase();
		var h = 5381;
		for (i in 0...s.length)
		{
			var cc:Null<Int> = s.charCodeAt(i);
			var c:Int = (cc != null) ? cc : 0;
			h = (((h << 5) + h + c) & 0x7FFFFFFF);
		}
		return MIUIX_INITIAL_PALETTE[h % MIUIX_INITIAL_PALETTE.length];
	}

	public static function extractMiuixInitial(dispName:String):String
	{
		if (dispName == null) return '?';
		var s = dispName.trim();
		while (s.length > 1 && (s.charAt(0) == '~' || s.charAt(0) == '@' || s.charAt(0) == '['))
			s = s.substr(1).trim();
		if (s.length == 0) return '?';
		return s.substr(0, 1).toUpperCase();
	}

	public static function makeMiuixInitialBgSprite(cx:Float, cy:Float, size:Int, seedName:String, ?cam:FlxCamera):FlxSprite
	{
		var col:Int = pickMiuixInitialColor(seedName);
		var key = 'uli_miuixinit_${size}_${col}';
		var g = fetchGfx(key);
		if (g == null)
		{
			var hi:Int = size * 2;
			var bmp = new BitmapData(hi, hi, true, 0x00000000);
			var sh = new Shape();
			var gfx = sh.graphics;
			var pad = 0.5;
			var innerS = Math.max(4.0, size - pad * 2.0);
			var rad = Math.max(5.0, innerS * 0.24);

			gfx.beginFill(col & 0xFFFFFF, 1.0);
			gfx.drawRoundRect(pad, pad, innerS, innerS, rad * 2.0, rad * 2.0);
			gfx.endFill();

			gfx.lineStyle(1.0, 0xFFFFFF, 0.22);
			gfx.drawRoundRect(pad + 0.5, pad + 0.5, Math.max(2.0, innerS - 1.0), Math.max(2.0, innerS - 1.0), Math.max(4.0, (rad - 0.4) * 2.0), Math.max(4.0, (rad - 0.4) * 2.0));

			var mat = new Matrix();
			mat.scale(2.0, 2.0);
			bmp.draw(sh, mat, null, null, null, true);
			g = storeGfx(key, bmp);
		}
		var s = new FlxSprite(Math.round(cx - size * 0.5), Math.round(cy - size * 0.5));
		s.loadGraphic(g);
		s.antialiasing = true;
		s.origin.set(0, 0);
		s.scale.set(0.5, 0.5);
		s.width = size;
		s.height = size;
		s.active = false;
		s.scrollFactor.set();
		if (cam != null) s.cameras = [cam];
		return s;
	}
}
