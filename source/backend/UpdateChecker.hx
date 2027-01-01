package backend;

import haxe.Json;
import haxe.io.Bytes;
#if sys
import sys.FileSystem;
import sys.thread.Mutex;
import sys.thread.Thread;
#end

using StringTools;

typedef UpdateCheckResult =
{
	var checked:Bool;
	var updateAvailable:Bool;
	var isHotfixSameTag:Bool;
	var isAssetRepair:Bool;
	var missingAssetCount:Int;
	var latestTag:String;
	var releaseName:String;
	var releaseUrl:String;
	var assetName:String;
	var assetUpdatedAt:String;
	var remoteCommitShort:String;
	var directDownloadUrl:String;
	var fallbackDownloadUrl:String;
	var downloadSha256:String;
	var downloadSizeBytes:Float;
	var patchAssetName:String;
	var patchDownloadUrl:String;
	var fallbackPatchDownloadUrl:String;
	var patchSha256:String;
	var patchSizeBytes:Float;
	var canUseDeltaPatch:Bool;
}

class UpdateChecker
{
	public static inline final GITHUB_OWNER:String = 'xUsoCarrusoX3';
	public static inline final GITHUB_REPO:String = 'Uli-engine';
	public static var CURRENT_RELEASE_TAG(get, never):String;
	static inline function get_CURRENT_RELEASE_TAG():String
		return states.MainMenuState.ulisegasVersion;
	public static inline final RELEASES_URL:String = 'https://github.com/xUsoCarrusoX3/Uli-engine/releases/latest';
	public static inline final MANIFEST_FALLBACK_URL:String = 'https://raw.githubusercontent.com/xUsoCarrusoX3/Uli-engine/main/version.json';

	public static final BUILD_UTC_EPOCH:Float = BuildInfoMacro.getBuildUtcEpoch();
	public static final BUILD_GIT_HASH:String = BuildInfoMacro.getBuildGitHash();
	public static final ONLINE_INTEGRITY_HASH:String = BuildInfoMacro.getOnlineIntegrityHash();
	public static var IS_FULL_EDITION(get, never):Bool;
	static var _cachedFullEdition:Null<Bool> = null;

	static function get_IS_FULL_EDITION():Bool
	{
		if (_cachedFullEdition == null)
			_cachedFullEdition = detectFullEdition();
		return _cachedFullEdition;
	}

	static function detectFullEdition():Bool
	{
		#if (windows && sys)
		try
		{
			var exeDir = haxe.io.Path.directory(Sys.programPath());
			if (exeDir == null || exeDir.length == 0) exeDir = Sys.getCwd();
			var wl = exeDir + '/assets/shared/weeks/weekList.txt';
			if (FileSystem.exists(wl))
			{
				var st = FileSystem.stat(wl);
				return st != null && st.size > 0;
			}
		}
		catch (_:Dynamic) {}
		#elseif android
		try
		{
			if (openfl.utils.Assets.exists('assets/shared/weeks/weekList.txt'))
			{
				var txt = openfl.utils.Assets.getText('assets/shared/weeks/weekList.txt');
				return txt != null && txt.trim().length > 0;
			}
		}
		catch (_:Dynamic) {}
		#end
		return #if FULL_ASSETS true #else false #end;
	}

	public static var result(default, null):UpdateCheckResult = makeEmptyResult();

	static var _started:Bool = false;
	public static var warningDismissed:Bool = false;
	public static var isPromptOpen:Bool = false;
	#if sys
	static var _mutex:Mutex = new Mutex();
	#end

	static function makeEmptyResult():UpdateCheckResult
	{
		return {
			checked: false,
			updateAvailable: false,
			isHotfixSameTag: false,
			isAssetRepair: false,
			missingAssetCount: 0,
			latestTag: CURRENT_RELEASE_TAG,
			releaseName: '',
			releaseUrl: RELEASES_URL,
			assetName: '',
			assetUpdatedAt: '',
			remoteCommitShort: '',
			directDownloadUrl: '',
			fallbackDownloadUrl: '',
			downloadSha256: '',
			downloadSizeBytes: 0,
			patchAssetName: '',
			patchDownloadUrl: '',
			fallbackPatchDownloadUrl: '',
			patchSha256: '',
			patchSizeBytes: 0,
			canUseDeltaPatch: false
		};
	}

	public static function checkAsync(force:Bool = false)
	{
		#if sys
		_mutex.acquire();
		if (_started && !force)
		{
			_mutex.release();
			return;
		}
		_started = true;
		_mutex.release();

		Thread.create(function()
		{
			var res = performCheckSync();
			_mutex.acquire();
			result = res;
			_mutex.release();
		});
		#end
	}

	public static function getResultSnapshot():UpdateCheckResult
	{
		#if sys
		_mutex.acquire();
		var snap:UpdateCheckResult = {
			checked: result.checked,
			updateAvailable: result.updateAvailable,
			isHotfixSameTag: result.isHotfixSameTag,
			isAssetRepair: result.isAssetRepair,
			missingAssetCount: result.missingAssetCount,
			latestTag: result.latestTag,
			releaseName: result.releaseName,
			releaseUrl: result.releaseUrl,
			assetName: result.assetName,
			assetUpdatedAt: result.assetUpdatedAt,
			remoteCommitShort: result.remoteCommitShort,
			directDownloadUrl: result.directDownloadUrl,
			fallbackDownloadUrl: result.fallbackDownloadUrl,
			downloadSha256: result.downloadSha256,
			downloadSizeBytes: result.downloadSizeBytes,
			patchAssetName: result.patchAssetName,
			patchDownloadUrl: result.patchDownloadUrl,
			fallbackPatchDownloadUrl: result.fallbackPatchDownloadUrl,
			patchSha256: result.patchSha256,
			patchSizeBytes: result.patchSizeBytes,
			canUseDeltaPatch: result.canUseDeltaPatch
		};
		_mutex.release();
		return snap;
		#else
		return result;
		#end
	}

	public static inline final ASSET_REPAIR_SNOOZE_SECONDS:Float = 30.0 * 86400.0;

	public static function isAssetRepairSnoozed():Bool
	{
		try
		{
			if (flixel.FlxG.save == null || flixel.FlxG.save.data == null) return false;
			var untilVal:Dynamic = Reflect.field(flixel.FlxG.save.data, 'assetRepairSnoozeUntil');
			if (untilVal == null) return false;
			var untilSec:Float = Std.parseFloat(Std.string(untilVal));
			if (Math.isNaN(untilSec) || untilSec <= 0) return false;
			return (Date.now().getTime() / 1000.0) < untilSec;
		}
		catch (_:Dynamic)
		{
			return false;
		}
	}

	public static function snoozeAssetRepair30Days()
	{
		try
		{
			if (flixel.FlxG.save != null && flixel.FlxG.save.data != null)
			{
				var untilSec:Float = (Date.now().getTime() / 1000.0) + ASSET_REPAIR_SNOOZE_SECONDS;
				Reflect.setField(flixel.FlxG.save.data, 'assetRepairSnoozeUntil', untilSec);
				flixel.FlxG.save.flush();
			}
		}
		catch (_:Dynamic) {}
	}

	public static function hasPendingUpdatePrompt():Bool
	{
		if (warningDismissed || isPromptOpen) return false;
		var snap = getResultSnapshot();
		if (!snap.checked || !snap.updateAvailable) return false;
		if (snap.isAssetRepair && isAssetRepairSnoozed()) return false;
		return true;
	}

	public static function parseIso8601UtcToEpoch(iso:String):Float
	{
		if (iso == null) return 0;
		var r = ~/^(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2}):(\d{2})/;
		if (!r.match(iso.trim())) return 0;
		var y:Int = Std.parseInt(r.matched(1));
		var m:Int = Std.parseInt(r.matched(2));
		var d:Int = Std.parseInt(r.matched(3));
		var hh:Int = Std.parseInt(r.matched(4));
		var mm:Int = Std.parseInt(r.matched(5));
		var ss:Int = Std.parseInt(r.matched(6));
		var yr:Int = y - (m <= 2 ? 1 : 0);
		var era = Std.int(Math.floor(yr / 400.0));
		var yoe:Int = yr - era * 400;
		var doy:Int = Std.int(Math.floor((153 * (m + (m > 2 ? -3 : 9)) + 2) / 5.0)) + d - 1;
		var doe:Int = yoe * 365 + Std.int(Math.floor(yoe / 4.0)) - Std.int(Math.floor(yoe / 100.0)) + doy;
		var days = era * 146097.0 + doe - 719468.0;
		return days * 86400.0 + hh * 3600.0 + mm * 60.0 + ss;
	}

	#if sys
	static function httpsGetJson(host:String, path:String):Dynamic
	{
		var sock:sys.ssl.Socket = null;
		try
		{
			sock = new sys.ssl.Socket();
			sock.verifyCert = false;
			sock.setHostname(host);
			sock.setTimeout(6.0);
			sock.connect(new sys.net.Host(host), 443);
			sock.handshake();

			var req = 'GET $path HTTP/1.0\r\n'
				+ 'Host: $host\r\n'
				+ 'User-Agent: UlisegasEngine/2.3\r\n'
				+ 'Accept: application/vnd.github+json\r\n'
				+ 'Connection: close\r\n\r\n';
			var reqBytes = Bytes.ofString(req);
			sock.output.writeFullBytes(reqBytes, 0, reqBytes.length);
			sock.output.flush();

			var buf = new haxe.io.BytesBuffer();
			var chunk = Bytes.alloc(4096);
			try
			{
				while (true)
				{
					var n = sock.input.readBytes(chunk, 0, chunk.length);
					if (n <= 0) break;
					buf.addBytes(chunk, 0, n);
					if (buf.length > 262144) break;
				}
			}
			catch (_:Dynamic) {}
			try { sock.close(); } catch (_:Dynamic) {}

			var raw = buf.getBytes().toString();
			var sep = raw.indexOf('\r\n\r\n');
			if (sep < 0) return null;
			var header = raw.substr(0, sep);
			var firstLine = header.split('\r\n')[0];
			if (firstLine.indexOf(' 200') < 0) return null;
			var body = raw.substr(sep + 4).trim();
			if (body.length == 0) return null;
			return Json.parse(body);
		}
		catch (_:Dynamic)
		{
			if (sock != null) try { sock.close(); } catch (_:Dynamic) {}
			return null;
		}
	}

	static function isWindowsPatchAsset(name:String):Bool
	{
		if (name == null) return false;
		var low = name.toLowerCase();
		return low.indexOf('windows') >= 0 && low.indexOf('-patch') >= 0 && (low.endsWith('.zip') || low.endsWith('.tar.xz'));
	}

	static function isLinuxPatchAsset(name:String):Bool
	{
		if (name == null) return false;
		var low = name.toLowerCase();
		return low.indexOf('linux') >= 0 && low.indexOf('-patch') >= 0 && (low.endsWith('.zip') || low.endsWith('.tar.xz'));
	}

	static function matchesCurrentPlatformAsset(name:String):Bool
	{
		if (name == null) return false;
		var low = name.toLowerCase();
		if (low.indexOf('-patch') >= 0 || low.endsWith('.json')) return false;
		#if android
		var isAndroid = (low.endsWith('.apk') || low.indexOf('android') >= 0);
		if (!isAndroid) return false;
		var hasArm64 = (low.indexOf('arm64') >= 0 || low.indexOf('64bit') >= 0);
		var hasArmv7 = (low.indexOf('armv7') >= 0 || low.indexOf('armeabi') >= 0 || low.indexOf('32bit') >= 0);
		#if HXCPP_ARM64
		if (hasArmv7 && !hasArm64) return false;
		#else
		if (hasArm64 && !hasArmv7) return false;
		#end
		return true;
		#elseif linux
		return low.indexOf('linux') >= 0 && (low.endsWith('.tar.xz') || low.endsWith('.zip'));
		#elseif windows
		return low.indexOf('linux') < 0 && (low.endsWith('.tar.xz') || low.endsWith('.zip'));
		#else
		return true;
		#end
	}

	static function isExactAbiMatch(name:String):Bool
	{
		#if android
		if (name == null) return false;
		var low = name.toLowerCase();
		#if HXCPP_ARM64
		return low.indexOf('arm64') >= 0 || low.indexOf('64bit') >= 0;
		#else
		return low.indexOf('armv7') >= 0 || low.indexOf('armeabi') >= 0 || low.indexOf('32bit') >= 0;
		#end
		#else
		return true;
		#end
	}

	static function checkLocalInstallSupportsDeltaPatch():Bool
	{
		#if (windows || linux)
		try
		{
			var exeDir = haxe.io.Path.directory(Sys.programPath());
			if (exeDir == null || exeDir.length == 0) exeDir = Sys.getCwd();
			var reqs:Array<String> = #if windows ['lime.ndll', 'plugins', 'assets/shared/weeks/weekList.txt'] #else ['lime.ndll', 'assets/shared/weeks/weekList.txt'] #end;
			for (r in reqs)
			{
				if (!FileSystem.exists(exeDir + '/' + r))
					return false;
			}
			if (IS_FULL_EDITION)
			{
				var wl = exeDir + '/assets/shared/weeks/weekList.txt';
				var st = FileSystem.stat(wl);
				if (st == null || st.size <= 0) return false;
			}
			return true;
		}
		catch (_:Dynamic) {}
		#end
		return false;
	}

	static function auditLocalAssets(manifest:Dynamic):{totalBad:Int, heavyBad:Int}
	{
		var totalBad = 0;
		var heavyBad = 0;
		#if (windows || linux)
		if (manifest == null) return {totalBad: 0, heavyBad: 0};
		try
		{
			var exeDir = haxe.io.Path.directory(Sys.programPath());
			if (exeDir == null || exeDir.length == 0) exeDir = Sys.getCwd();

			inline function checkList(arrDyn:Dynamic)
			{
				if (!Std.isOfType(arrDyn, Array)) return;
				var arr:Array<Dynamic> = cast arrDyn;
				for (entry in arr)
				{
					if (!Std.isOfType(entry, Array)) continue;
					var pair:Array<Dynamic> = cast entry;
					if (pair.length < 2 || pair[0] == null || pair[1] == null) continue;
					var relPath = Std.string(pair[0]);
					#if linux
					if (relPath.toLowerCase().startsWith('plugins/') && relPath.toLowerCase().endsWith('.dll')) continue;
					#end
					var expectedSize:Float = Std.parseFloat(Std.string(pair[1]));
					if (relPath.length == 0 || Math.isNaN(expectedSize) || expectedSize < 0) continue;
					var inPatch = (pair.length >= 3 && Std.string(pair[2]) == '1');

					var fullPath = exeDir + '/' + relPath;
					var ok = false;
					if (FileSystem.exists(fullPath))
					{
						try
						{
							var st = FileSystem.stat(fullPath);
							if (st != null && st.size == Std.int(expectedSize))
								ok = true;
						}
						catch (_:Dynamic) {}
					}
					if (!ok)
					{
						totalBad++;
						if (!inPatch) heavyBad++;
					}
				}
			}

			checkList(Reflect.field(manifest, 'assetCheckBase'));
			if (IS_FULL_EDITION)
				checkList(Reflect.field(manifest, 'assetCheckFull'));
		}
		catch (_:Dynamic) {}
		#end
		return {totalBad: totalBad, heavyBad: heavyBad};
	}

	static function httpsGetJsonFollowUrl(urlStr:String, maxRedirects:Int = 5):Dynamic
	{
		var curUrl:String = urlStr;
		for (_ in 0...(maxRedirects + 1))
		{
			var u = ~/^https:\/\/([^\/:?#]+)(?::(\d+))?(\/.*)?$/i;
			if (!u.match(curUrl)) return null;
			var host:String = u.matched(1);
			var port:Int = (u.matched(2) != null && u.matched(2).length > 0) ? Std.parseInt(u.matched(2)) : 443;
			var path:String = (u.matched(3) != null && u.matched(3).length > 0) ? u.matched(3) : '/';

			var sock:sys.ssl.Socket = null;
			try
			{
				sock = new sys.ssl.Socket();
				sock.verifyCert = false;
				sock.setHostname(host);
				sock.setTimeout(7.0);
				sock.connect(new sys.net.Host(host), port);
				sock.handshake();

				var req = 'GET $path HTTP/1.0\r\n'
					+ 'Host: $host\r\n'
					+ 'User-Agent: UlisegasEngine/2.3\r\n'
					+ 'Accept: application/json,*/*\r\n'
					+ 'Connection: close\r\n\r\n';
				var reqBytes = Bytes.ofString(req);
				sock.output.writeFullBytes(reqBytes, 0, reqBytes.length);
				sock.output.flush();

				var buf = new haxe.io.BytesBuffer();
				var chunk = Bytes.alloc(4096);
				try
				{
					while (true)
					{
						var n = sock.input.readBytes(chunk, 0, chunk.length);
						if (n <= 0) break;
						buf.addBytes(chunk, 0, n);
						if (buf.length > 524288) break;
					}
				}
				catch (_:Dynamic) {}
				try { sock.close(); } catch (_:Dynamic) {}

				var raw = buf.getBytes().toString();
				var sep = raw.indexOf('\r\n\r\n');
				if (sep < 0) return null;
				var header = raw.substr(0, sep);
				var lines = header.split('\r\n');
				var statusLine = lines.length > 0 ? lines[0] : '';
				if (statusLine.indexOf(' 301') >= 0 || statusLine.indexOf(' 302') >= 0 || statusLine.indexOf(' 303') >= 0 || statusLine.indexOf(' 307') >= 0 || statusLine.indexOf(' 308') >= 0)
				{
					var nextLoc = '';
					for (ln in lines)
					{
						if (ln.toLowerCase().startsWith('location:'))
						{
							nextLoc = ln.substr(9).trim();
							break;
						}
					}
					if (nextLoc.startsWith('https://')) { curUrl = nextLoc; continue; }
					return null;
				}
				if (statusLine.indexOf(' 200') < 0) return null;
				var body = raw.substr(sep + 4).trim();
				if (body.length == 0) return null;
				return Json.parse(body);
			}
			catch (_:Dynamic)
			{
				if (sock != null) try { sock.close(); } catch (_:Dynamic) {}
				return null;
			}
		}
		return null;
	}

	static function normalizeCustomReleaseName(rawName:String, tag:String):String
	{
		if (rawName == null) return '';
		var clean = rawName.trim();
		if (clean.length == 0) return '';
		var low = clean.toLowerCase();
		var tagClean:String = (tag != null) ? tag.trim().toLowerCase() : '';
		var noV:String = tagClean.startsWith('v') ? tagClean.substr(1) : tagClean;
		if (tagClean.length > 0 && (
			low == tagClean
			|| low == noV
			|| low == 'v$noV'
			|| low == 'uli engine $tagClean'
			|| low == 'uli engine v$noV'
			|| low == 'uli engine $noV'
			|| low == 'ulisegas engine $tagClean'
			|| low == 'ulisegas engine v$noV'
			|| low == 'release $tagClean'
			|| low == 'release v$noV'
			|| low == 'update $tagClean'
			|| low == 'update v$noV'
		))
			return '';
		return clean;
	}

	static function checkViaManifestFallback():UpdateCheckResult
	{
		var out = makeEmptyResult();
		var m:Dynamic = httpsGetJsonFollowUrl(MANIFEST_FALLBACK_URL, 5);
		if (m == null) return out;

		var tag:String = m.tag != null ? Std.string(m.tag).trim() : (m.version != null ? Std.string(m.version).trim() : '');
		if (tag.length == 0) return out;

		var rawUpdateName:Dynamic = Reflect.field(m, 'updateName');
		if (rawUpdateName == null) rawUpdateName = Reflect.field(m, 'releaseName');
		if (rawUpdateName == null) rawUpdateName = Reflect.field(m, 'update_name');
		if (rawUpdateName == null) rawUpdateName = Reflect.field(m, 'name');
		if (rawUpdateName == null) rawUpdateName = Reflect.field(m, 'title');

		out.checked = true;
		out.latestTag = tag;
		out.releaseName = normalizeCustomReleaseName(rawUpdateName != null ? Std.string(rawUpdateName) : '', tag);
		var relUrl:String = (m.release_url != null) ? Std.string(m.release_url) : (m.releaseUrl != null ? Std.string(m.releaseUrl) : '');
		out.releaseUrl = relUrl.startsWith('https://') ? relUrl : RELEASES_URL;
		var remoteSha:String = m.commit != null ? Std.string(m.commit).trim().toLowerCase() : '';
		if (remoteSha.length >= 7) out.remoteCommitShort = remoteSha.substr(0, 7);

		var assets:Dynamic = m.assets;
		if (assets != null)
		{
			#if windows
			var patchObj:Dynamic = Reflect.field(assets, 'windows_patch');
			if (patchObj != null && patchObj.url != null && Std.string(patchObj.url).startsWith('https://'))
			{
				out.patchAssetName = patchObj.name != null ? Std.string(patchObj.name) : '';
				out.patchDownloadUrl = Std.string(patchObj.url);
				out.patchSizeBytes = patchObj.size != null ? Std.parseFloat(Std.string(patchObj.size)) : 0;
			}
			var platKey = Reflect.hasField(assets, 'windows') ? 'windows' : (IS_FULL_EDITION ? 'windows_full' : 'windows_lite');
			#elseif linux
			var patchObj:Dynamic = Reflect.field(assets, 'linux_patch');
			if (patchObj != null && patchObj.url != null && Std.string(patchObj.url).startsWith('https://'))
			{
				out.patchAssetName = patchObj.name != null ? Std.string(patchObj.name) : '';
				out.patchDownloadUrl = Std.string(patchObj.url);
				out.patchSizeBytes = patchObj.size != null ? Std.parseFloat(Std.string(patchObj.size)) : 0;
			}
			var platKey = Reflect.hasField(assets, 'linux') ? 'linux' : '';
			#elseif android
			var abiKey = IS_FULL_EDITION
				? (#if HXCPP_ARM64 'android_full_arm64' #else 'android_full_armv7' #end)
				: (#if HXCPP_ARM64 'android_lite_arm64' #else 'android_lite_armv7' #end);
			var platKey = Reflect.hasField(assets, 'android') ? 'android'
				: (Reflect.hasField(assets, abiKey) ? abiKey : (IS_FULL_EDITION ? 'android_full' : 'android_lite'));
			#else
			var platKey = '';
			#end
			if (platKey.length > 0)
			{
				var platObj:Dynamic = Reflect.field(assets, platKey);
				if (platObj != null && platObj.url != null)
				{
					out.assetName = platObj.name != null ? Std.string(platObj.name) : '';
					out.directDownloadUrl = Std.string(platObj.url);
					out.downloadSizeBytes = platObj.size != null ? Std.parseFloat(Std.string(platObj.size)) : 0;
				}
			}
		}

		var tagCmp:Int = compareVersionTags(tag, CURRENT_RELEASE_TAG);
		if (tagCmp < 0)
		{
			// local build is newer than the public release (e.g., testing a draft/beta build)
			// never prompt a downgrade or asset-repair mismatch against an older public manifest
			out.updateAvailable = false;
			out.isHotfixSameTag = false;
			return out;
		}

		var assetAudit = #if (windows || linux) auditLocalAssets(m) #else {totalBad: 0, heavyBad: 0} #end;
		out.missingAssetCount = assetAudit.totalBad;
		out.canUseDeltaPatch = #if (windows || linux) (out.patchDownloadUrl.length > 0 && checkLocalInstallSupportsDeltaPatch() && assetAudit.heavyBad == 0) #else false #end;

		if (tagCmp > 0)
		{
			out.updateAvailable = true;
			out.isHotfixSameTag = false;
			return out;
		}
		if (remoteSha.length >= 7 && BUILD_GIT_HASH.length >= 7)
		{
			var same = remoteSha.startsWith(BUILD_GIT_HASH) || BUILD_GIT_HASH.startsWith(remoteSha);
			if (!same)
			{
				out.updateAvailable = true;
				out.isHotfixSameTag = true;
				return out;
			}
		}
		#if (windows || linux)
		// recover FULL/base asset integrity check: even on the latest version/commit, if local
		// game assets are missing or outdated compared to the release manifest, offer a 1-click sync
		if (assetAudit.totalBad > 0 && (out.directDownloadUrl.length > 0 || (out.canUseDeltaPatch && out.patchDownloadUrl.length > 0)))
		{
			out.updateAvailable = true;
			out.isHotfixSameTag = true;
			out.isAssetRepair = true;
		}
		#end
		return out;
	}

	static function resolveServerEdgeManifestUrl():String
	{
		try
		{
			var base:String = online.OnlineManager.getConnectedHttpBaseUrl();
			if (base == null) return '';
			base = base.trim();
			while (base.endsWith('/'))
				base = base.substr(0, base.length - 1);
			if (!base.startsWith('https://') || base.length <= 8)
				return '';

			var info:Dynamic = httpsGetJsonFollowUrl(base + '/api/server/info', 2);
			if (info == null || info.ok != true)
				return '';

			var rawUrl:String = info.updateManifestUrl != null ? Std.string(info.updateManifestUrl).trim() : '';
			if (rawUrl.startsWith('https://'))
				return rawUrl;

			// Fallback for servers that advertise netPolicy.dropRelayUrl ending in /api/drop
			var np:Dynamic = Reflect.field(info, 'netPolicy');
			if (np != null && np.dropRelayUrl != null)
			{
				var relay:String = Std.string(np.dropRelayUrl).trim();
				if (relay.startsWith('https://') && relay.endsWith('/api/drop'))
					return relay.substr(0, relay.length - '/api/drop'.length) + '/api/version.json';
			}
		}
		catch (_:Dynamic) {}
		return '';
	}

	static function checkViaEdgeManifest(manifestUrl:String):UpdateCheckResult
	{
		var out = makeEmptyResult();
		if (manifestUrl == null || !manifestUrl.startsWith('https://')) return out;
		var m:Dynamic = httpsGetJsonFollowUrl(manifestUrl, 3);
		if (m == null || m.ok != true) return out;

		var tag:String = m.tag != null ? Std.string(m.tag).trim() : (m.version != null ? Std.string(m.version).trim() : '');
		if (tag.length == 0) return out;

		out.checked = true;
		out.latestTag = tag;
		out.releaseUrl = RELEASES_URL;
		var remoteSha:String = m.commit != null ? Std.string(m.commit).trim().toLowerCase() : '';
		if (remoteSha.length >= 7) out.remoteCommitShort = remoteSha.substr(0, 7);

		var dls:Dynamic = Reflect.field(m, 'downloads');
		if (dls != null)
		{
			#if windows
			var patchObj:Dynamic = Reflect.field(dls, 'windows-patch');
			var platObj:Dynamic = Reflect.field(dls, 'windows');
			#elseif linux
			var patchObj:Dynamic = Reflect.field(dls, 'linux-patch');
			var platObj:Dynamic = Reflect.field(dls, 'linux');
			#elseif android
			var patchObj:Dynamic = null;
			var platObj:Dynamic = Reflect.field(dls, 'apk');
			#else
			var patchObj:Dynamic = null;
			var platObj:Dynamic = null;
			#end

			if (patchObj != null)
			{
				var pEdge:String = patchObj.url != null ? Std.string(patchObj.url).trim() : '';
				var pGh:String = patchObj.githubUrl != null ? Std.string(patchObj.githubUrl).trim() : '';
				var pReady:Bool = (patchObj.ready == true) && pEdge.startsWith('https://');
				out.patchAssetName = patchObj.fileName != null ? Std.string(patchObj.fileName) : '';
				out.patchDownloadUrl = pReady ? pEdge : (pGh.startsWith('https://') ? pGh : '');
				out.fallbackPatchDownloadUrl = (pReady && pGh.startsWith('https://')) ? pGh : '';
				out.patchSha256 = patchObj.sha256 != null ? Std.string(patchObj.sha256).trim().toLowerCase() : '';
				out.patchSizeBytes = patchObj.size != null ? Std.parseFloat(Std.string(patchObj.size)) : 0;
			}

			if (platObj != null)
			{
				var dEdge:String = platObj.url != null ? Std.string(platObj.url).trim() : '';
				var dGh:String = platObj.githubUrl != null ? Std.string(platObj.githubUrl).trim() : '';
				var dReady:Bool = (platObj.ready == true) && dEdge.startsWith('https://');
				out.assetName = platObj.fileName != null ? Std.string(platObj.fileName) : '';
				out.directDownloadUrl = dReady ? dEdge : (dGh.startsWith('https://') ? dGh : '');
				out.fallbackDownloadUrl = (dReady && dGh.startsWith('https://')) ? dGh : '';
				out.downloadSha256 = platObj.sha256 != null ? Std.string(platObj.sha256).trim().toLowerCase() : '';
				out.downloadSizeBytes = platObj.size != null ? Std.parseFloat(Std.string(platObj.size)) : 0;
			}
		}

		var tagCmp:Int = compareVersionTags(tag, CURRENT_RELEASE_TAG);
		if (tagCmp < 0)
		{
			out.updateAvailable = false;
			out.isHotfixSameTag = false;
			return out;
		}
		out.canUseDeltaPatch = #if (windows || linux) (out.patchDownloadUrl.length > 0 && checkLocalInstallSupportsDeltaPatch()) #else false #end;
		if (tagCmp > 0)
		{
			out.updateAvailable = true;
			out.isHotfixSameTag = false;
			return out;
		}
		if (remoteSha.length >= 7 && BUILD_GIT_HASH.length >= 7)
		{
			var same = remoteSha.startsWith(BUILD_GIT_HASH) || BUILD_GIT_HASH.startsWith(remoteSha);
			if (!same)
			{
				out.updateAvailable = true;
				out.isHotfixSameTag = true;
				return out;
			}
		}
		return out;
	}

	static function performCheckSync():UpdateCheckResult
	{
		// primary: ask the online server if it exposes an edge update manifest (e.g. tablet + Cloudflare cache)
		var edgeUrl:String = resolveServerEdgeManifestUrl();
		if (edgeUrl.length > 0)
		{
			var edgeRes = checkViaEdgeManifest(edgeUrl);
			if (edgeRes.checked && (edgeRes.directDownloadUrl.length > 0 || !edgeRes.updateAvailable))
				return edgeRes;
		}

		// secondary: read raw version.json from the public repo
		var manifestRes = checkViaManifestFallback();
		if (manifestRes.checked && (manifestRes.directDownloadUrl.length > 0 || !manifestRes.updateAvailable))
			return manifestRes;

		var out = makeEmptyResult();

		var rel:Dynamic = httpsGetJson('api.github.com', '/repos/$GITHUB_OWNER/$GITHUB_REPO/releases/latest');
		if (rel == null)
			return manifestRes.checked ? manifestRes : out;

		var latestTag:String = rel.tag_name != null ? Std.string(rel.tag_name).trim() : '';
		if (latestTag.length == 0) return out;

		out.checked = true;
		out.latestTag = latestTag;
		out.releaseName = normalizeCustomReleaseName(rel.name != null ? Std.string(rel.name) : '', latestTag);
		out.releaseUrl = (rel.html_url != null && Std.string(rel.html_url).startsWith('https://')) ? Std.string(rel.html_url) : RELEASES_URL;

		var matchedAssetTime:Float = 0;
		var patchAssetTime:Float = 0;
		var latestAnyAssetTime:Float = 0;
		if (Std.isOfType(rel.assets, Array))
		{
			for (a in (cast rel.assets : Array<Dynamic>))
			{
				if (a == null || a.name == null) continue;
				var aName = Std.string(a.name);
				var updStr:String = a.updated_at != null ? Std.string(a.updated_at) : '';
				var updEpoch:Float = parseIso8601UtcToEpoch(updStr);
				var dlUrl:String = (a.browser_download_url != null) ? Std.string(a.browser_download_url) : '';
				var aSize:Float = (a.size != null) ? Std.parseFloat(Std.string(a.size)) : 0;
				if (Math.isNaN(aSize)) aSize = 0;
				if (updEpoch > latestAnyAssetTime) latestAnyAssetTime = updEpoch;

				#if windows
				if (isWindowsPatchAsset(aName) && dlUrl.startsWith('https://'))
				{
					// prefer zero-dependency.zip patch over.tar.xz (Windows 10 bsdtar lacks native xz filter)
					var isZip = aName.toLowerCase().endsWith('.zip');
					var haveZip = out.patchAssetName.toLowerCase().endsWith('.zip');
					if (out.patchDownloadUrl.length == 0 || (isZip && !haveZip))
					{
						out.patchAssetName = aName;
						out.patchDownloadUrl = dlUrl;
						out.patchSizeBytes = aSize;
						patchAssetTime = updEpoch;
					}
				}
				#elseif linux
				if (isLinuxPatchAsset(aName) && dlUrl.startsWith('https://'))
				{
					var isZip = aName.toLowerCase().endsWith('.zip');
					var haveZip = out.patchAssetName.toLowerCase().endsWith('.zip');
					if (out.patchDownloadUrl.length == 0 || (isZip && !haveZip))
					{
						out.patchAssetName = aName;
						out.patchDownloadUrl = dlUrl;
						out.patchSizeBytes = aSize;
						patchAssetTime = updEpoch;
					}
				}
				#end

				if (matchesCurrentPlatformAsset(aName))
				{
					var preferThis = (out.assetName.length == 0)
						|| (isExactAbiMatch(aName) && !isExactAbiMatch(out.assetName))
						|| (isExactAbiMatch(aName) == isExactAbiMatch(out.assetName));
					if (preferThis)
					{
						out.assetName = aName;
						out.assetUpdatedAt = updStr;
						out.directDownloadUrl = dlUrl;
						out.downloadSizeBytes = aSize;
						matchedAssetTime = updEpoch;
					}
				}
			}
		}

		out.canUseDeltaPatch = #if (windows || linux) (out.patchDownloadUrl.length > 0 && checkLocalInstallSupportsDeltaPatch()) #else false #end;

		// compare release tags semantically (e.g. v4.4 > v4.3.2)
		// if the local build is newer than the public release, never prompt a downgrade
		var latestTagCmp:Int = compareVersionTags(latestTag, CURRENT_RELEASE_TAG);
		if (latestTagCmp < 0)
		{
			out.updateAvailable = false;
			out.isHotfixSameTag = false;
			return out;
		}
		if (latestTagCmp > 0)
		{
			out.updateAvailable = true;
			out.isHotfixSameTag = false;
			return out;
		}

		// same release tag: prefer exact source commit SHA from raw version.json
		// , falling back to the GitHub tag SHA
		var remoteSha = '';
		var manifestObj:Dynamic = httpsGetJsonFollowUrl(MANIFEST_FALLBACK_URL, 5);
		if (manifestObj != null && manifestObj.commit != null)
		{
			var mTag:String = manifestObj.tag != null ? Std.string(manifestObj.tag).trim() : '';
			if (mTag.length == 0 || mTag.toLowerCase() == latestTag.toLowerCase())
				remoteSha = Std.string(manifestObj.commit).trim().toLowerCase();
		}
		if (remoteSha.length < 7)
		{
			var refObj:Dynamic = httpsGetJson('api.github.com', '/repos/$GITHUB_OWNER/$GITHUB_REPO/git/ref/tags/' + StringTools.urlEncode(latestTag));
			if (refObj != null && refObj.object != null && refObj.object.sha != null)
			{
				remoteSha = Std.string(refObj.object.sha).trim().toLowerCase();
				if (refObj.object.type == 'tag' && remoteSha.length >= 7)
				{
					var tagObj:Dynamic = httpsGetJson('api.github.com', '/repos/$GITHUB_OWNER/$GITHUB_REPO/git/tags/' + remoteSha);
					if (tagObj != null && tagObj.object != null && tagObj.object.sha != null)
						remoteSha = Std.string(tagObj.object.sha).trim().toLowerCase();
				}
			}
		}
		if (remoteSha.length >= 7)
			out.remoteCommitShort = remoteSha.substr(0, 7);

		var bestPlatformTime:Float = out.canUseDeltaPatch ? Math.max(matchedAssetTime, patchAssetTime) : matchedAssetTime;
		var effectiveAssetTime:Float = bestPlatformTime > 0 ? bestPlatformTime : latestAnyAssetTime;

		// primary hotfix detection: compare exact commit SHA of the GitHub release tag vs this build's commit SHA
		if (remoteSha.length >= 7 && BUILD_GIT_HASH.length >= 7)
		{
			var isSameCommit = remoteSha.startsWith(BUILD_GIT_HASH) || BUILD_GIT_HASH.startsWith(remoteSha);
			if (isSameCommit)
			{
				out.updateAvailable = false;
				out.isHotfixSameTag = false;
				return out;
			}
			if (effectiveAssetTime > (BUILD_UTC_EPOCH - 600.0))
			{
				out.updateAvailable = true;
				out.isHotfixSameTag = true;
			}
			return out;
		}

		// fallback hotfix detection only when commit SHA could not be resolved (e.g. GitHub API rate limit)
		// require a generous 12-hour margin so multi-target release builds never false-trigger
		if (effectiveAssetTime > (BUILD_UTC_EPOCH + 43200.0))
		{
			out.updateAvailable = true;
			out.isHotfixSameTag = true;
		}

		return out;
	}

	static function compareVersionTags(remoteTag:String, localTag:String):Int
	{
		var a = (remoteTag != null ? remoteTag.trim() : '');
		var b = (localTag != null ? localTag.trim() : '');
		if (a.toLowerCase() == b.toLowerCase()) return 0;
		if (a.startsWith('v') || a.startsWith('V')) a = a.substr(1);
		if (b.startsWith('v') || b.startsWith('V')) b = b.substr(1);

		var aDash = a.indexOf('-');
		var bDash = b.indexOf('-');
		var aCore = aDash >= 0 ? a.substr(0, aDash) : a;
		var bCore = bDash >= 0 ? b.substr(0, bDash) : b;
		if (aCore == '5.1.11' && bCore == '5.1.2') return -1;
		if (aCore == '5.1.2' && bCore == '5.1.11') return 1;
		var aSuffix = aDash >= 0 ? a.substr(aDash + 1) : '';
		var bSuffix = bDash >= 0 ? b.substr(bDash + 1) : '';

		var aParts = aCore.split('.');
		var bParts = bCore.split('.');
		var maxLen = aParts.length > bParts.length ? aParts.length : bParts.length;
		for (i in 0...maxLen)
		{
			var av:Null<Int> = (i < aParts.length) ? Std.parseInt(aParts[i]) : 0;
			var bv:Null<Int> = (i < bParts.length) ? Std.parseInt(bParts[i]) : 0;
			var ai:Int = av != null ? av : 0;
			var bi:Int = bv != null ? bv : 0;
			if (ai != bi) return ai > bi ? 1 : -1;
		}
		if (aSuffix != bSuffix)
		{
			var asv:Null<Int> = aSuffix.length > 0 ? Std.parseInt(aSuffix) : 0;
			var bsv:Null<Int> = bSuffix.length > 0 ? Std.parseInt(bSuffix) : 0;
			var asi:Int = asv != null ? asv : 0;
			var bsi:Int = bsv != null ? bsv : 0;
			if (asi != bsi) return asi > bsi ? 1 : -1;
			return aSuffix > bSuffix ? 1 : -1;
		}
		return 0;
	}
	#end
}
