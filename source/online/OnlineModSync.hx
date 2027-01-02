package online;

import haxe.Json;
import haxe.crypto.Crc32;
import haxe.io.Bytes;
import haxe.zip.Compress;
import haxe.zip.Uncompress;
#if sys
import sys.FileSystem;
import sys.io.File;
import sys.thread.Mutex;
import sys.thread.Thread;
#end

using StringTools;

typedef ModManifestEntry =
{
	var p:String; // relative posix path inside mod root
	var s:Int;    // source byte size
	var c:String; // 8-char uppercase CRC32 hex of source
}

typedef TransferProgress =
{
	var active:Bool;
	var isUploading:Bool;
	var isOptimizing:Bool;
	var transferId:String;
	var modFolder:String;
	var filesDone:Int;
	var totalFiles:Int;
	var bytesDone:Int;
	var totalBytes:Int;
	var sourceBytesDone:Float;
	var wireBytesDone:Float;
	var pngOptCount:Int;
	var oggOptCount:Int;
	var speedBps:Float;
	var currentFile:String;
	var percent:Int;
	var transport:String; // 'p2p' | 'lan' | 'relay' | ''
}

typedef HostUploadJob =
{
	var transferId:String;
	var modFolder:String;
	var cancelled:Bool;
	var ackedSeq:Int;
	var silent:Bool;
	var isOptimizing:Bool;
	var filesDone:Int;
	var totalFiles:Int;
	var bytesDone:Int;
	var totalBytes:Int;
	var manifestTotalBytes:Float;
	var resumeBaseBytes:Float;
	var sourceBytesDone:Float;
	var wireBytesDone:Float;
	var pngOptCount:Int;
	var oggOptCount:Int;
	var speedBps:Float;
	var currentFile:String;
	var transport:String;
}

typedef ModDiffResult =
{
	var missing:Array<Int>;
	var missingBytes:Int;
	var alteredCount:Int;
	var alteredScripts:Int;
	var alteredChars:Int;
	var alteredSprites:Int;
	var extraScripts:Int;
	var requireStrictCache:Bool;
}

class OnlineModSync
{
	public static inline final CHUNK_SIZE:Int = 65536; // 64 KB chunks for smooth low-latency WebSocket interleaving
	public static inline final MAX_IN_FLIGHT:Int = 8; // 512 KB sliding window (high throughput without TCP bufferbloat / ping spikes)
	public static inline final MAGIC_MOD_CHUNK:Int = 0x01;
	public static inline final MAGIC_MOD_BUNDLE:Int = 0x03;
	public static inline final FLAG_COMPRESSED:Int = 1;
	public static inline final FLAG_EOF:Int = 2;
	public static inline final FLAG_LZ4:Int = 4;
	public static inline final BUNDLE_MAX_ITEM_BYTES:Int = 32768; // pack small files <= 32 KB into shared micro-bundles
	public static inline final BUNDLE_MAX_TEXT_ITEM_BYTES:Int = 65536; // pack compressible text files <= 64 KB into shared micro-bundles
	public static inline final BUNDLE_MAX_RAW_BYTES:Int = 327680; // up to 320 KB raw per bundle frame (< MAX_CHUNK_PAYLOAD_BYTES)
	public static inline final BUNDLE_MAX_ITEMS:Int = 64;
	public static inline final BASE_ONLINE_MOD_FOLDER:String = 'BaseGame_Online';

	// hard transfer security caps & smart modsCache/ retention policy
	public static inline final MAX_MANIFEST_FILES:Int = 8000;
	public static inline final MAX_SINGLE_FILE_BYTES:Int = 268435456; // 256 MB per file
	public static inline final MAX_MANIFEST_TOTAL_BYTES:Int = 1073741824; // 1 GB total transfer
	public static inline final MAX_CHUNK_PAYLOAD_BYTES:Int = 524288; // 512 KB decompressed chunk cap
	public static inline final CACHE_TTL_DAYS:Int = 7;
	public static inline final CACHE_MAX_BYTES:Float = 600.0 * 1024.0 * 1024.0; // 600 MB LRU cap

	static final BLOCKED_EXTS:Array<String> = [
		'.exe', '.dll', '.so', '.dylib', '.bat', '.cmd', '.ps1', '.sh',
		'.msi', '.apk', '.vbs', '.scr', '.jar', '.com', '.pif', '.reg', '.lnk',
		'.py', '.js', '.mjs', '.cjs', '.hta', '.wsf', '.html', '.htm', '.svg'
	];

	static final ALLOWED_EXTS:Array<String> = [
		'.png', '.jpg', '.jpeg', '.webp', '.bmp', '.astc',
		'.xml', '.txt', '.json', '.lang', '.ini', '.cfg', '.csv', '.md', '.dat',
		'.ogg', '.wav', '.mp3', '.flac',
		'.lua', '.hx', '.hxc',
		'.frag', '.vert', '.glsl',
		'.ttf', '.otf', '.fnt',
		'.mp4', '.webm', '.mov', '.mkv', '.vdim'
	];

	static final COMPRESSIBLE_EXTS:Array<String> = [
		'.json', '.xml', '.lua', '.hx', '.hxc', '.txt', '.frag', '.vert', '.glsl', '.lang', '.ini', '.csv', '.md'
	];

	static var _crcCache:Map<String, {size:Int, mtime:Float, crc:String}> = new Map();
	static var _crcCacheCount:Int = 0;
	static inline final MAX_CRC_CACHE_ENTRIES:Int = 2048;
	static var _cacheMutex:Mutex = new Mutex();
	static var _optMutex:Mutex = new Mutex();
	static var _hostBaseSources:Map<String, {isAsset:Bool, src:String}> = new Map();
	static var _hostFallbackSources:Map<String, {isAsset:Bool, src:String}> = new Map();

	public static function isCustomPauseScript(scriptPath:String, ?preloadedSrc:String = null):Bool
	{
		if (scriptPath == null || scriptPath.length == 0) return false;
		var norm = scriptPath.replace('\\', '/').toLowerCase();
		if (!norm.endsWith('.lua') && !norm.endsWith('.hx') && !norm.endsWith('.hxc')) return false;
		var slashIdx:Int = norm.lastIndexOf('/');
		var baseName:String = (slashIdx >= 0) ? norm.substr(slashIdx + 1) : norm;
		var hasGameplayHooks = false;
		var hijacksPause = false;
		if (preloadedSrc != null && preloadedSrc.length > 0)
		{
			var lowSrc = preloadedSrc.toLowerCase();
			hasGameplayHooks = lowSrc.contains('function goodnotehit')
				|| lowSrc.contains('function opponentnotehit')
				|| lowSrc.contains('function notemiss')
				|| lowSrc.contains('function onstephit')
				|| lowSrc.contains('function onbeathit')
				|| lowSrc.contains('function onevent')
				|| lowSrc.contains('function onsongstart');
			var hasFakePause = (lowSrc.contains('fakepaused') || lowSrc.contains('fakepause') || lowSrc.contains('custompause'));
			var hasPauseHook = (lowSrc.contains('function onpause') || lowSrc.contains('onpause('));
			hijacksPause = (hasFakePause && (lowSrc.contains('keyjustpressed') || lowSrc.contains('conductor.songposition') || lowSrc.contains('opencustomsubstate')))
				|| (hasPauseHook && (lowSrc.contains('opencustomsubstate') || lowSrc.contains('pausesubstate')));
		}
		if (hijacksPause && !hasGameplayHooks) return true;
		if ((baseName.contains('pause') || baseName.contains('pausa')) && !hasGameplayHooks) return true;
		return false;
	}

	public static var progress(default, null):TransferProgress = makeEmptyProgress();
	public static var lastOptSummary(default, null):String = '';
	public static var onGuestFileReceived:String->String->Void = null;
	static var _progMutex:Mutex = new Mutex();

	// concurrent multi-guest host uploads
	static var _uploadsMutex:Mutex = new Mutex();
	static var _activeUploads:Map<String, HostUploadJob> = new Map();
	static var _explicitCancelledIds:Map<String, Bool> = new Map();

	// shared desktop RAM read cache during concurrent multi-guest uploads
	static inline final UPLOAD_READ_CACHE_MAX_BYTES:Int = #if mobile 0 #else 50331648 #end; // 48 MB cap on desktop, disabled on mobile
	static inline final UPLOAD_READ_CACHE_MAX_FILE:Int = 8388608; // cache individual files up to 8 MB
	static var _uploadReadCacheMutex:Mutex = new Mutex();
	static var _uploadReadCache:Map<String, {bytes:Bytes, size:Int, mtime:Float, lastUse:Float}> = new Map();
	static var _uploadReadCacheBytes:Int = 0;

	// guest download state
	static var _dlMutex:Mutex = new Mutex();
	static var _dlLock:sys.thread.Lock = new sys.thread.Lock();
	static var _dlQueue:Array<{kind:Int, gen:Int, data:Bytes, tid:String, sendAck:String->Int->Int->Int->Void, onAllComplete:String->Void}> = [];
	static var _dlQueueBytes:Int = 0;
	static var _dlWorkerStarted:Bool = false;
	static var _dlGen:Int = 0;

	// session cache for immutable base-game character/stage JSONs & OpenFL asset IDs
	static var _baseCacheInit:Bool = false;
	static var _cachedBaseAssetIds:Array<String> = [];
	static var _cachedBaseCharJsons:Map<String, String> = new Map();
	static var _cachedBaseStageJsons:Map<String, String> = new Map();

	static var _activeDownloadId:String = '';
	static var _downloadAcceptedSrcTid:String = '';
	static var _downloadModFolder:String = '';
	static var _downloadDestRoot:String = '';
	static var _downloadIsTempCache:Bool = false;
	static var _downloadIsOptimized:Bool = false;
	static var _downloadIsExtreme:Bool = false;
	static var _downloadManifest:Array<ModManifestEntry> = [];
	static var _downloadTotalFiles:Int = 0;
	static var _downloadTotalBytes:Int = 0;
	static var _downloadFilesDone:Int = 0;
	static var _downloadBytesDone:Int = 0;
	static var _downloadSourceBytesDone:Float = 0;
	static var _downloadWireBytesDone:Float = 0;
	static var _downloadPngOptCount:Int = 0;
	static var _downloadOggOptCount:Int = 0;
	static var _downloadStartTime:Float = 0;
	static var _downloadLastSpeedTime:Float = 0;
	static var _downloadLastSpeedBytes:Float = 0;
	static var _downloadEwmaSpeedBps:Float = 0;
	static var _downloadExpectedIndices:Map<Int, Bool> = new Map();
	public static var lastDownloadMissingCount:Int = 0;
	public static var lastDownloadSampleMissing:String = '';
	static var _downloadChunkCount:Int = 0;
	static var _downloadCurFileBytes:Int = 0;
	static var _downloadLastAckStamp:Float = 0.0;
	static var _downloadOptCrcs:Map<String, String> = new Map();
	static var _downloadOptDirtyCount:Int = 0;
	static var _downloadLastOptSaveAt:Float = 0.0;
	static var _downloadSyncMeta:Map<String, String> = new Map();
	static var _downloadSyncDirtyCount:Int = 0;
	static var _downloadLastSyncSaveAt:Float = 0.0;
	static var _downloadManifestTotalBytes:Float = 0.0;
	static var _downloadResumeBaseBytes:Float = 0.0;
	static var _downloadOpenFile:sys.io.FileOutput = null;
	static var _downloadOpenIdx:Int = -1;

	static function flushOptCrcsSnapshotLocked()
	{
		if (_downloadDestRoot.length == 0) return;
		var rootCopy = _downloadDestRoot;
		if (_downloadIsOptimized && _downloadOptDirtyCount > 0)
		{
			var snap = new Map<String, String>();
			for (k => v in _downloadOptCrcs) snap.set(k, v);
			_downloadOptDirtyCount = 0;
			_downloadLastOptSaveAt = Sys.time();
			try { saveOptCrcIndex(rootCopy, snap); } catch (_:Dynamic) {}
		}
		if (_downloadSyncDirtyCount > 0)
		{
			var sSnap = new Map<String, String>();
			for (k => v in _downloadSyncMeta) sSnap.set(k, v);
			_downloadSyncDirtyCount = 0;
			_downloadLastSyncSaveAt = Sys.time();
			try { saveSyncMetaIndex(rootCopy, sSnap); } catch (_:Dynamic) {}
		}
	}

	static function makeEmptyProgress():TransferProgress
	{
		return {
			active: false,
			isUploading: false,
			isOptimizing: false,
			transferId: '',
			modFolder: '',
			filesDone: 0,
			totalFiles: 0,
			bytesDone: 0,
			totalBytes: 0,
			sourceBytesDone: 0,
			wireBytesDone: 0,
			pngOptCount: 0,
			oggOptCount: 0,
			speedBps: 0,
			currentFile: '',
			percent: 0,
			transport: ''
		};
	}

	public static function setTransferTransport(transferId:String, mode:String)
	{
		var cleanMode:String = mode != null ? mode : '';
		if (transferId != null && transferId.length > 0)
		{
			_uploadsMutex.acquire();
			var job = _activeUploads.get(transferId);
			if (job != null) job.transport = cleanMode;
			_uploadsMutex.release();
		}
		_progMutex.acquire();
		if (progress.active && (transferId == null || transferId.length == 0 || progress.transferId == transferId || progress.isUploading))
			progress.transport = cleanMode;
		_progMutex.release();
	}

	static function publishAggregatedHostProgress(
		?updTid:String = null,
		updBytesDone:Int = -1,
		updFilesDone:Int = -1,
		updSrcDone:Float = -1.0,
		updWireDone:Float = -1.0,
		updPngOpt:Int = -1,
		updOggOpt:Int = -1,
		updSpeedBps:Float = -1.0,
		?updFile:String = null
	):Bool
	{
		var visCount = 0;
		var firstTid = '';
		var firstMod = '';
		var anyOpt = false;
		var sumFilesDone = 0;
		var sumTotalFiles = 0;
		var sumBytesDone = 0;
		var sumTotalBytes = 0;
		var sumManifestBytes = 0.0;
		var sumResumeBase = 0.0;
		var sumSrcDone = 0.0;
		var sumWireDone = 0.0;
		var sumPngOpt = 0;
		var sumOggOpt = 0;
		var sumSpeedBps = 0.0;
		var repFile = '';
		var repTransport = '';

		_uploadsMutex.acquire();
		if (updTid != null)
		{
			var target = _activeUploads.get(updTid);
			if (target != null && !target.cancelled && !target.silent)
			{
				if (updBytesDone >= 0) target.bytesDone = updBytesDone;
				if (updFilesDone >= 0) target.filesDone = updFilesDone;
				if (updSrcDone >= 0.0) target.sourceBytesDone = updSrcDone;
				if (updWireDone >= 0.0) target.wireBytesDone = updWireDone;
				if (updPngOpt >= 0) target.pngOptCount = updPngOpt;
				if (updOggOpt >= 0) target.oggOptCount = updOggOpt;
				if (updSpeedBps >= 0.0) target.speedBps = updSpeedBps;
				if (updFile != null && updFile.length > 0) target.currentFile = updFile;
			}
		}
		for (j in _activeUploads)
		{
			if (j == null || j.cancelled || j.silent) continue;
			visCount++;
			if (firstTid.length == 0)
			{
				firstTid = j.transferId;
				firstMod = j.modFolder;
			}
			if (j.isOptimizing) anyOpt = true;
			sumFilesDone += j.filesDone;
			sumTotalFiles += j.totalFiles;
			sumBytesDone += j.bytesDone;
			sumTotalBytes += j.totalBytes;
			sumManifestBytes += j.manifestTotalBytes;
			sumResumeBase += j.resumeBaseBytes;
			sumSrcDone += j.sourceBytesDone;
			sumWireDone += j.wireBytesDone;
			sumPngOpt += j.pngOptCount;
			sumOggOpt += j.oggOptCount;
			sumSpeedBps += j.speedBps;
			if (j.currentFile != null && j.currentFile.length > 0) repFile = j.currentFile;
			if (j.transport != null && j.transport.length > 0) repTransport = j.transport;
		}
		_uploadsMutex.release();

		if (visCount <= 0) return false;

		var effDone:Float = (sumSrcDone > sumBytesDone) ? sumSrcDone : sumBytesDone;
		var pct:Int = if (sumManifestBytes > 0.0 && sumManifestBytes >= sumTotalBytes)
			Std.int(Math.min(99, Math.round(((sumResumeBase + effDone) / sumManifestBytes) * 100.0)))
		else if (sumTotalBytes > 0)
			Std.int(Math.min(99, Math.round((effDone / sumTotalBytes) * 100.0)))
		else if (sumTotalFiles > 0)
			Std.int(Math.min(99, Math.round((sumFilesDone / sumTotalFiles) * 100.0)))
		else
			0;

		_progMutex.acquire();
		var prevTransport = progress.transport;
		progress = {
			active: true,
			isUploading: true,
			isOptimizing: anyOpt,
			transferId: firstTid,
			modFolder: firstMod,
			filesDone: sumFilesDone,
			totalFiles: sumTotalFiles,
			bytesDone: sumBytesDone,
			totalBytes: sumTotalBytes,
			sourceBytesDone: sumSrcDone,
			wireBytesDone: sumWireDone,
			pngOptCount: sumPngOpt,
			oggOptCount: sumOggOpt,
			speedBps: sumSpeedBps,
			currentFile: repFile.length > 0 ? repFile : (anyOpt ? 'Optimizing & streaming...' : 'Streaming...'),
			percent: pct,
			transport: repTransport.length > 0 ? repTransport : prevTransport
		};
		_progMutex.release();
		return true;
	}

	public static function isAnyTransferActive():Bool
	{
		var busy = false;
		_progMutex.acquire();
		if (progress.active) busy = true;
		_progMutex.release();
		if (busy) return true;
		_uploadsMutex.acquire();
		for (j in _activeUploads)
		{
			if (j != null && !j.silent) { busy = true; break; }
		}
		_uploadsMutex.release();
		if (busy) return true;
		_dlMutex.acquire();
		if (_activeDownloadId.length > 0) busy = true;
		_dlMutex.release();
		return busy;
	}

	static var _logMutex:Mutex = new Mutex();
	static var _transferLogs:Array<String> = [];
	static var _techSessionHeaderWritten:Bool = false;

	public static function getTechLogPath():String
	{
		#if mobile
		return mobile.StorageUtil.getModsCacheDirectory() + 'uli_online_tech.log';
		#else
		var baseDir = '';
		try
		{
			var prog:String = Sys.programPath();
			if (prog != null && prog.length > 0)
			{
				var norm = prog.replace('\\', '/');
				var lastSlash:Int = norm.lastIndexOf('/');
				if (lastSlash > 0) baseDir = norm.substr(0, lastSlash + 1);
			}
		}
		catch (_:Dynamic) {}
		if (baseDir.length == 0) baseDir = './';
		return baseDir + 'logs/uli_online_tech.log';
		#end
	}

	static function appendTechLogLineLocked(entry:String)
	{
		try
		{
			var techPath:String = getTechLogPath();
			ensureParentDir(techPath);
			if (!_techSessionHeaderWritten)
			{
				_techSessionHeaderWritten = true;
				var dNow = Date.now().toString();
				var osTag:String = #if windows 'Windows' #elseif android 'Android' #else 'Sys' #end;
				var hdr = '===== Uli Engine Tech Log ($osTag | $dNow | game=${states.MainMenuState.ulisegasVersion}) =====\n';
				if (FileSystem.exists(techPath))
				{
					if (FileSystem.stat(techPath).size > 2097152)
					{
						var tail = File.getContent(techPath);
						if (tail.length > 524288) tail = tail.substr(tail.length - 524288);
						File.saveContent(techPath, tail + '\n' + hdr);
					}
					else
					{
						var f = File.append(techPath, false);
						f.writeString(hdr);
						f.close();
					}
				}
				else
				{
					File.saveContent(techPath, hdr);
				}
			}
			var fOut = FileSystem.exists(techPath) ? File.append(techPath, false) : File.write(techPath, false);
			fOut.writeString(entry + '\n');
			fOut.close();
		}
		catch (_:Dynamic) {}
	}

	public static function addTechLog(category:String, line:String, isError:Bool = false)
	{
		if (line == null) return;
		var d = Date.now();
		inline function pad2(n:Int):String return n < 10 ? ('0' + n) : Std.string(n);
		var datePart = d.getFullYear() + '-' + pad2(d.getMonth() + 1) + '-' + pad2(d.getDate());
		var timePart = pad2(d.getHours()) + ':' + pad2(d.getMinutes()) + ':' + pad2(d.getSeconds());
		var cat = (category != null && category.trim().length > 0) ? category.trim().toUpperCase() : 'TECH';
		var lvl = isError ? 'ERR' : 'INF';
		var entry = '[$datePart $timePart][$lvl][$cat] $line';
		trace('[TechLog] $entry');
		_logMutex.acquire();
		appendTechLogLineLocked(entry);
		_logMutex.release();
	}

	public static function addTransferLog(line:String, isError:Bool = false)
	{
		if (line == null) return;
		var d = Date.now();
		inline function pad2(n:Int):String return n < 10 ? ('0' + n) : Std.string(n);
		var stamp = pad2(d.getHours()) + ':' + pad2(d.getMinutes()) + ':' + pad2(d.getSeconds());
		var datePart = d.getFullYear() + '-' + pad2(d.getMonth() + 1) + '-' + pad2(d.getDate());
		var tag = isError ? 'ERR' : 'NET';
		var entry = '[$stamp][$tag] $line';
		var techEntry = '[$datePart $stamp][$tag][SYNC] $line';
		trace('[TransferLog] $entry');
		P2PDebugLog.info('FLOW', isError ? '[ERR] $line' : line);
		_logMutex.acquire();
		_transferLogs.push(entry);
		while (_transferLogs.length > 150) _transferLogs.shift();
		try
		{
			var logPath = mobile.StorageUtil.getModsCacheDirectory() + 'transfer_log.txt';
			ensureParentDir(logPath);
			if (FileSystem.exists(logPath))
			{
				try
				{
					if (FileSystem.stat(logPath).size > 262144)
						File.saveContent(logPath, _transferLogs.join('\n') + '\n');
					else
					{
						var f = File.append(logPath, false);
						f.writeString(entry + '\n');
						f.close();
					}
				}
				catch (_:Dynamic) {}
			}
			else
			{
				File.saveContent(logPath, entry + '\n');
			}
		}
		catch (_:Dynamic) {}
		appendTechLogLineLocked(techEntry);
		_logMutex.release();
	}

	public static function getTransferLogTail(maxLines:Int = 40):Array<String>
	{
		_logMutex.acquire();
		var len = _transferLogs.length;
		var start = len > maxLines ? (len - maxLines) : 0;
		var out = _transferLogs.slice(start);
		_logMutex.release();
		return out;
	}

	public static function setExternalUploadProgress(
		transferId:String,
		modFolder:String,
		bytesDone:Int,
		totalBytes:Int,
		speedBps:Float,
		currentFile:String,
		percent:Int,
		transport:String = 'DROP'
	)
	{
		_progMutex.acquire();
		progress.active = true;
		progress.isUploading = true;
		progress.isOptimizing = false;
		progress.transferId = transferId != null ? transferId : '';
		progress.modFolder = modFolder != null ? modFolder : progress.modFolder;
		progress.bytesDone = bytesDone;
		progress.totalBytes = totalBytes > 0 ? totalBytes : progress.totalBytes;
		progress.sourceBytesDone = bytesDone;
		progress.wireBytesDone = bytesDone;
		progress.speedBps = speedBps;
		progress.currentFile = currentFile != null ? currentFile : '';
		progress.percent = Std.int(Math.max(0, Math.min(99, percent)));
		progress.transport = transport != null ? transport : 'DROP';
		_progMutex.release();
	}

	public static function setExternalHostUploadProgress(
		transferId:String,
		bytesDone:Int,
		totalBytes:Int,
		speedBps:Float,
		label:String,
		percent:Int
	)
	{
		_progMutex.acquire();
		if (transferId != null && transferId.length > 0 && _activeDownloadId.length > 0 && _activeDownloadId == transferId)
		{
			// Only display host upload progress while guest has not received downloaded bytes yet
			if (_downloadBytesDone <= 0 && _downloadFilesDone <= 0)
			{
				progress.active = true;
				progress.isUploading = true;
				progress.isOptimizing = false;
				progress.transferId = transferId;
				progress.bytesDone = bytesDone;
				if (totalBytes > 0) progress.totalBytes = totalBytes;
				progress.sourceBytesDone = bytesDone;
				progress.wireBytesDone = bytesDone;
				progress.speedBps = speedBps;
				progress.currentFile = (label != null && label.length > 0) ? ('Host: ' + label) : 'Host uploading...';
				progress.percent = Std.int(Math.max(0, Math.min(99, percent)));
				progress.transport = 'DROP';
			}
		}
		_progMutex.release();
	}

	public static function clearProgressIf(transferId:String)
	{
		_progMutex.acquire();
		if (progress.active && (transferId == null || transferId.length == 0 || progress.transferId == transferId))
			progress = makeEmptyProgress();
		_progMutex.release();
	}

	public static function updateGuestDownloadHttpProgress(
		transferId:String,
		currentLabel:String,
		speedBps:Float
	)
	{
		_progMutex.acquire();
		if (progress.active && !progress.isUploading && progress.transferId == transferId)
		{
			if (currentLabel != null && currentLabel.length > 0)
				progress.currentFile = currentLabel;
			if (speedBps > 0)
				progress.speedBps = (progress.speedBps <= 512) ? speedBps : (progress.speedBps * 0.45 + speedBps * 0.55);
			progress.transport = 'DROP';
		}
		_progMutex.release();
	}

	public static function getProgressSnapshot():TransferProgress
	{
		_progMutex.acquire();
		var snap:TransferProgress = {
			active: progress.active,
			isUploading: progress.isUploading,
			isOptimizing: progress.isOptimizing,
			transferId: progress.transferId,
			modFolder: progress.modFolder,
			filesDone: progress.filesDone,
			totalFiles: progress.totalFiles,
			bytesDone: progress.bytesDone,
			totalBytes: progress.totalBytes,
			sourceBytesDone: progress.sourceBytesDone,
			wireBytesDone: progress.wireBytesDone,
			pngOptCount: progress.pngOptCount,
			oggOptCount: progress.oggOptCount,
			speedBps: progress.speedBps,
			currentFile: progress.currentFile,
			percent: progress.percent,
			transport: progress.transport
		};
		_progMutex.release();
		return snap;
	}

	public static function sanitizeModFolder(raw:String):String
	{
		if (raw == null) return '';
		// keep valid OS folder characters (including &, ',, +, unicode letters, spaces, etc.)
		// and only strip illegal filesystem / path-traversal characters
		var s = raw.trim();
		s = ~/[\\\/:*?"<>|\x00-\x1f]+/g.replace(s, '_');
		while (s.indexOf('..') >= 0) s = s.replace('..', '_');
		while (s.startsWith('.')) s = s.substr(1);
		while (s.endsWith('.')) s = s.substr(0, s.length - 1);
		return s.trim();
	}

	public static function hasPermanentMod(modFolder:String):Bool
	{
		#if sys
		var safeMod = sanitizeModFolder(modFolder);
		if (safeMod.length == 0 || safeMod == BASE_ONLINE_MOD_FOLDER) return false;
		var direct = mobile.StorageUtil.getModsDirectory() + safeMod;
		return FileSystem.exists(direct) && FileSystem.isDirectory(direct);
		#else
		return false;
		#end
	}

	public static function resolveHostSourceRoot(modFolder:String):String
	{
		var safeMod = sanitizeModFolder(modFolder);
		if (safeMod.length == 0) return '';
		#if sys
		var direct = mobile.StorageUtil.getModsDirectory() + safeMod;
		if (FileSystem.exists(direct) && FileSystem.isDirectory(direct))
			return direct;
		var cached = getGuestTargetRoot(safeMod, true);
		if (FileSystem.exists(cached) && FileSystem.isDirectory(cached))
			return cached;
		return direct;
		#else
		return mobile.StorageUtil.getModsDirectory() + safeMod;
		#end
	}

	public static function getGuestTargetRoot(modFolder:String, isTemporaryCache:Bool):String
	{
		var safeMod = sanitizeModFolder(modFolder);
		return (isTemporaryCache ? mobile.StorageUtil.getModsCacheDirectory() : mobile.StorageUtil.getModsDirectory()) + safeMod;
	}

	public static function getHostOptMirrorRoot(modFolder:String, ?extreme:Null<Bool>):String
	{
		var safeMod = sanitizeModFolder(modFolder);
		var isExt:Bool = (extreme != null) ? (extreme == true) : OnlineManager.isStreamOptExtreme();
		return mobile.StorageUtil.getModsCacheDirectory() + (isExt ? '.opt_ext/' : '.opt/') + safeMod;
	}

	public static function sanitizeHostOptMirror(modFolder:String, ?extreme:Null<Bool>)
	{
		#if sys
		if (modFolder == null || modFolder.trim().length == 0) return;
		var safeMod = sanitizeModFolder(modFolder);
		if (safeMod.length == 0 || safeMod == BASE_ONLINE_MOD_FOLDER) return;
		var realRoot = resolveHostSourceRoot(safeMod);
		var optRoot = getHostOptMirrorRoot(safeMod, extreme);
		if (!FileSystem.exists(optRoot) || !FileSystem.isDirectory(optRoot)) return;
		var realExists = FileSystem.exists(realRoot) && FileSystem.isDirectory(realRoot);

		function pruneDir(relDir:String):Bool
		{
			var curAbs = (relDir.length > 0) ? (optRoot + '/' + relDir) : optRoot;
			var items:Array<String> = [];
			try { items = FileSystem.readDirectory(curAbs); } catch (_:Dynamic) { return false; }
			var hasRemaining = false;
			for (entry in items)
			{
				if (entry == null || entry.length == 0) continue;
				var rel = (relDir.length > 0) ? (relDir + '/' + entry) : entry;
				var abs = curAbs + '/' + entry;
				var lowRel = rel.toLowerCase();
				if (lowRel == '_online_skins' || lowRel.startsWith('_online_skins/'))
				{
					hasRemaining = true;
					continue;
				}
				if (FileSystem.isDirectory(abs))
				{
					if (pruneDir(rel))
						hasRemaining = true;
					else
					{
						try { FileSystem.deleteDirectory(abs); } catch (_:Dynamic) { hasRemaining = true; }
					}
				}
				else
				{
					if (entry.startsWith('.'))
					{
						hasRemaining = true;
						continue;
					}
					var baseRel:String = lowRel.endsWith('.srccrc') ? rel.substr(0, rel.length - 7)
						: (lowRel.endsWith('.paircrc') ? rel.substr(0, rel.length - 8)
						: (lowRel.endsWith('.extcrc') ? rel.substr(0, rel.length - 7) : rel));
					if (baseRel.toLowerCase().startsWith('_norepack/'))
						baseRel = baseRel.substr(10);
					else if (baseRel.toLowerCase().startsWith('_pair/'))
						baseRel = baseRel.substr(6);
					var keep = realExists && FileSystem.exists(realRoot + '/' + baseRel) && !FileSystem.isDirectory(realRoot + '/' + baseRel);
					if (!keep)
					{
						try { FileSystem.deleteFile(abs); } catch (_:Dynamic) { hasRemaining = true; }
					}
					else
					{
						hasRemaining = true;
					}
				}
			}
			return hasRemaining;
		}
		pruneDir('');
		#end
	}

	static final TOP_ASSET_DIRS:Array<String> = [
		'data', 'songs', 'images', 'sounds', 'music', 'videos',
		'characters', 'stages', 'weeks', 'fonts', 'shaders', 'scripts',
		'custom_events', 'custom_notetypes'
	];

	static function stripEmbeddedAssetPrefix(id:String):String
	{
		if (id == null || id.length == 0) return '';
		if (id.startsWith('assets/shared/')) return id.substr('assets/shared/'.length);
		if (id.startsWith('assets/'))
		{
			var rest = id.substr('assets/'.length);
			var sl = rest.indexOf('/');
			if (sl > 0)
			{
				var topSeg = rest.substr(0, sl).toLowerCase();
				if (!TOP_ASSET_DIRS.contains(topSeg))
					return rest.substr(sl + 1);
			}
			return rest;
		}
		return '';
	}

	static function stageEmbeddedAssetsOnMain(assetIds:Array<String>, ?relFilter:String->Bool):Map<String, String>
	{
		var out:Map<String, String> = new Map();
		#if sys
		if (assetIds == null || assetIds.length == 0) return out;
		var stageRoot = mobile.StorageUtil.getModsCacheDirectory() + '.base_stage';
		for (id in assetIds)
		{
			if (id == null || id.length == 0) continue;
			var rel:String = stripEmbeddedAssetPrefix(id);
			if (rel.length == 0 || !isSafeRelativePath(rel) || out.exists(rel)) continue;
			if (relFilter != null && !relFilter(rel)) continue;

			var stagedPath = stageRoot + '/' + rel;
			var alreadyReady = false;
			if (FileSystem.exists(stagedPath) && !FileSystem.isDirectory(stagedPath))
			{
				try
				{
					if (FileSystem.stat(stagedPath).size > 0)
						alreadyReady = true;
				}
				catch (_:Dynamic) {}
			}
			if (!alreadyReady)
			{
				try
				{
					var b:Bytes = lime.utils.Assets.getBytes(id);
					if (b == null) continue;
					ensureParentDir(stagedPath);
					File.saveBytes(stagedPath, b);
					alreadyReady = true;
				}
				catch (e:Dynamic)
				{
					trace('[OnlineModSync] Failed to stage embedded asset "$id": $e');
				}
			}
			if (alreadyReady)
				out.set(rel, stagedPath);
		}
		#end
		return out;
	}

	public static function isSafeRelativePath(rel:String):Bool
	{
		if (rel == null || rel.length == 0 || rel.length > 240) return false;
		if (rel.indexOf('\x00') >= 0 || rel.indexOf('\\') >= 0 || rel.indexOf(':') >= 0) return false;
		if (rel.startsWith('/') || rel.endsWith('/')) return false;

		var parts = rel.split('/');
		for (part in parts)
		{
			if (part.length == 0 || part == '.' || part == '..' || part.startsWith('.'))
				return false;
		}

		var lower = rel.toLowerCase();
		if (lower.endsWith('.onlinepart') || lower.endsWith('.opttmp') || lower.endsWith('.srccrc')) return false;
		for (ext in BLOCKED_EXTS)
		{
			if (lower.endsWith(ext)) return false;
		}
		var dotIdx = lower.lastIndexOf('.');
		var slashIdx = lower.lastIndexOf('/');
		if (dotIdx <= slashIdx || dotIdx < 0) return false;
		var fileExt = lower.substr(dotIdx);
		for (okExt in ALLOWED_EXTS)
		{
			if (fileExt == okExt) return true;
		}
		return false;
	}

	static function isCompressible(rel:String):Bool
	{
		var lower = rel.toLowerCase();
		for (ext in COMPRESSIBLE_EXTS)
		{
			if (lower.endsWith(ext)) return true;
		}
		return false;
	}

	static function isProtectedPngForStreamOpt(rel:String):Bool
	{
		var low = rel.toLowerCase();
		return low.indexOf('pixel') >= 0
			|| low.indexOf('icons/') >= 0
			|| low.indexOf('noteskins') >= 0
			|| low.indexOf('note_assets') >= 0
			|| low.indexOf('notesplashes') >= 0
			|| low.indexOf('alphabet') >= 0;
	}

	static function parseLooseJson(raw:String):Dynamic
	{
		if (raw == null || raw.length == 0) return null;
		var txt = CoolUtil.stripBom(raw);
		try { return Json.parse(txt); }
		catch (_:Dynamic)
		{
			try { return tjson.TJSON.parse(txt); } catch (_:Dynamic) {}
		}
		return null;
	}

	inline public static function formatBytes(bytes:Float):String
		return CoolUtil.formatBytes(bytes);

	#if sys
	public static function getOnlineCacheBytes():Float
	{
		var dir = mobile.StorageUtil.getModsCacheDirectory();
		if (!FileSystem.exists(dir) || !FileSystem.isDirectory(dir)) return 0;
		return calcDirBytesRecursive(dir);
	}

	static function calcDirBytesRecursive(dir:String):Float
	{
		var total:Float = 0;
		try
		{
			for (entry in FileSystem.readDirectory(dir))
			{
				var full = dir + (dir.endsWith('/') ? '' : '/') + entry;
				if (FileSystem.isDirectory(full)) total += calcDirBytesRecursive(full);
				else
				{
					try { total += FileSystem.stat(full).size; } catch (_:Dynamic) {}
				}
			}
		}
		catch (_:Dynamic) {}
		return total;
	}

	public static function clearOnlineCache()
	{
		var dir = mobile.StorageUtil.getModsCacheDirectory();
		if (!FileSystem.exists(dir)) return;
		deleteDirContents(dir);
	}

	static var _cacheMetaMutex:Mutex = new Mutex();
	static inline final CACHE_META_FILE:String = '.cache_meta.json';

	static function loadCacheMetaLocked(cacheDir:String):Map<String, Float>
	{
		var map = new Map<String, Float>();
		var metaPath = cacheDir + CACHE_META_FILE;
		if (!FileSystem.exists(metaPath)) return map;
		try
		{
			var parsed:Dynamic = Json.parse(File.getContent(metaPath));
			if (parsed != null)
			{
				for (k in Reflect.fields(parsed))
				{
					var v:Float = Std.parseFloat(Std.string(Reflect.field(parsed, k)));
					if (!Math.isNaN(v) && v > 0) map.set(k, v);
				}
			}
		}
		catch (_:Dynamic) {}
		return map;
	}

	static function saveCacheMetaLocked(cacheDir:String, map:Map<String, Float>)
	{
		try
		{
			if (!FileSystem.exists(cacheDir)) ensureParentDir(cacheDir + 'dummy');
			var obj:Dynamic = {};
			for (k => v in map) Reflect.setField(obj, k, Math.floor(v));
			File.saveContent(cacheDir + CACHE_META_FILE, Json.stringify(obj));
		}
		catch (_:Dynamic) {}
	}

	public static function touchModCache(modFolder:String)
	{
		var safeMod = sanitizeModFolder(modFolder);
		if (safeMod.length == 0) return;
		var cacheDir = mobile.StorageUtil.getModsCacheDirectory();
		_cacheMetaMutex.acquire();
		try
		{
			var map = loadCacheMetaLocked(cacheDir);
			map.set(safeMod, Math.floor(Date.now().getTime() / 1000.0));
			saveCacheMetaLocked(cacheDir, map);
		}
		catch (_:Dynamic) {}
		_cacheMetaMutex.release();
	}

	static function cleanOrphanTempFiles(dir:String, cutoffSec:Float)
	{
		try
		{
			for (entry in FileSystem.readDirectory(dir))
			{
				var full = dir + (dir.endsWith('/') ? '' : '/') + entry;
				if (FileSystem.isDirectory(full))
				{
					cleanOrphanTempFiles(full, cutoffSec);
				}
				else
				{
					var low = entry.toLowerCase();
					if (low.endsWith('.onlinepart') || low.indexOf('.opttmp_') >= 0)
					{
						try
						{
							var st = FileSystem.stat(full);
							var mt = (st != null && st.mtime != null) ? (st.mtime.getTime() / 1000.0) : 0.0;
							if (mt <= cutoffSec) FileSystem.deleteFile(full);
						}
						catch (_:Dynamic) {}
					}
				}
			}
		}
		catch (_:Dynamic) {}
	}

	static function removeDirRecursive(dir:String)
	{
		if (!FileSystem.exists(dir)) return;
		deleteDirContents(dir);
		try { FileSystem.deleteDirectory(dir); } catch (_:Dynamic) {}
	}

	static function purgeOnlineSkinInContainer(containerRoot:String, wantLow:String):Int
	{
		var count = 0;
		if (!FileSystem.exists(containerRoot) || !FileSystem.isDirectory(containerRoot)) return 0;
		try
		{
			for (modEntry in FileSystem.readDirectory(containerRoot))
			{
				if (modEntry == null || modEntry.length == 0 || modEntry.startsWith('.')) continue;
				var skinsDir = containerRoot + (containerRoot.endsWith('/') ? '' : '/') + modEntry + '/_online_skins';
				if (!FileSystem.exists(skinsDir) || !FileSystem.isDirectory(skinsDir)) continue;
				try
				{
					for (sk in FileSystem.readDirectory(skinsDir))
					{
						if (sk != null && sk.toLowerCase() == wantLow)
						{
							removeDirRecursive(skinsDir + '/' + sk);
							count++;
						}
					}
					if (FileSystem.exists(skinsDir) && FileSystem.readDirectory(skinsDir).length == 0)
						try { FileSystem.deleteDirectory(skinsDir); } catch (_:Dynamic) {}
				}
				catch (_:Dynamic) {}
			}
		}
		catch (_:Dynamic) {}
		return count;
	}

	public static function purgeCachedSkin(skinKey:String):Int
	{
		if (skinKey == null) return 0;
		var wantLow = skinKey.trim().toLowerCase();
		if (wantLow.length == 0) return 0;

		var removed = 0;
		var cacheBase:String = mobile.StorageUtil.getModsCacheDirectory();
		removed += purgeOnlineSkinInContainer(cacheBase, wantLow);
		removed += purgeOnlineSkinInContainer(cacheBase + '.opt/', wantLow);
		removed += purgeOnlineSkinInContainer(cacheBase + '.opt_ext/', wantLow);

		for (optBucket in ['.skin_opt_lite/', '.skin_opt_ext/'])
		{
			var optDir = cacheBase + optBucket;
			if (!FileSystem.exists(optDir) || !FileSystem.isDirectory(optDir)) continue;
			try
			{
				for (entry in FileSystem.readDirectory(optDir))
				{
					if (entry == null) continue;
					var low = entry.toLowerCase();
					if (low == wantLow || low.startsWith(wantLow + '_'))
					{
						removeDirRecursive(optDir + entry);
						removed++;
					}
				}
			}
			catch (_:Dynamic) {}
		}

		if (removed > 0)
			Paths.clearMissingImageCache();
		return removed;
	}

	public static function pruneStaleModCacheAsync(
		?protectedMod:String = '',
		?onDone:Int->Float->Void = null,
		maxAgeDays:Int = CACHE_TTL_DAYS,
		maxTotalBytes:Float = -1
	)
	{
		var safeProtected = sanitizeModFolder(protectedMod);
		Thread.create(function()
		{
			var deletedCount = 0;
			var remainingBytes:Float = 0;
			try
			{
				var cacheDir = mobile.StorageUtil.getModsCacheDirectory();
				if (FileSystem.exists(cacheDir) && FileSystem.isDirectory(cacheDir))
				{
					var nowSec = Date.now().getTime() / 1000.0;
					var ttlCutoff:Float = nowSec - (Math.max(1, maxAgeDays) * 86400.0);
					cleanOrphanTempFiles(cacheDir, nowSec - 3600.0);

					_cacheMetaMutex.acquire();
					var meta = loadCacheMetaLocked(cacheDir);
					_cacheMetaMutex.release();

					var seenMods = new Map<String, Bool>();
					var metaChanged = false;
					var survivors:Array<{name:String, lastUsed:Float}> = [];

					function sweepBucket(rootDir:String)
					{
						if (!FileSystem.exists(rootDir) || !FileSystem.isDirectory(rootDir)) return;
						for (item in FileSystem.readDirectory(rootDir))
						{
							if (item == null || item.length == 0 || item.startsWith('.')) continue;
							var full = rootDir + (rootDir.endsWith('/') ? '' : '/') + item;
							if (!FileSystem.isDirectory(full)) continue;
							if (seenMods.exists(item)) continue;
							seenMods.set(item, true);

							var dirMtime:Float = 0;
							try
							{
								var st = FileSystem.stat(full);
								if (st != null && st.mtime != null) dirMtime = st.mtime.getTime() / 1000.0;
							}
							catch (_:Dynamic) {}
							var metaTime:Float = meta.exists(item) ? meta.get(item) : 0;
							var lastUsed = Math.max(metaTime, dirMtime);
							if (lastUsed <= 0) lastUsed = nowSec;
							if (!meta.exists(item))
							{
								meta.set(item, lastUsed);
								metaChanged = true;
							}

							if (safeProtected.length > 0 && item == safeProtected)
								continue;

							if (lastUsed < ttlCutoff)
							{
								removeDirRecursive(cacheDir + item);
								removeDirRecursive(cacheDir + '.opt/' + item);
								removeDirRecursive(cacheDir + '.opt_ext/' + item);
								meta.remove(item);
								metaChanged = true;
								deletedCount++;
							}
							else
							{
								survivors.push({name: item, lastUsed: lastUsed});
							}
						}
					}

					sweepBucket(cacheDir);
					sweepBucket(cacheDir + '.opt/');
					sweepBucket(cacheDir + '.opt_ext/');

					remainingBytes = calcDirBytesRecursive(cacheDir);
					var effectiveCap:Float = (maxTotalBytes < 0) ? (OnlineCloudDrop.dynamicCacheMaxMb * 1024.0 * 1024.0) : maxTotalBytes;
					if (effectiveCap > 0 && remainingBytes > effectiveCap && survivors.length > 0)
					{
						survivors.sort(function(a, b) return a.lastUsed < b.lastUsed ? -1 : (a.lastUsed > b.lastUsed ? 1 : 0));
						for (sv in survivors)
						{
							if (remainingBytes <= effectiveCap) break;
							var svBytes:Float = calcDirBytesRecursive(cacheDir + sv.name)
								+ calcDirBytesRecursive(cacheDir + '.opt/' + sv.name)
								+ calcDirBytesRecursive(cacheDir + '.opt_ext/' + sv.name);
							removeDirRecursive(cacheDir + sv.name);
							removeDirRecursive(cacheDir + '.opt/' + sv.name);
							removeDirRecursive(cacheDir + '.opt_ext/' + sv.name);
							meta.remove(sv.name);
							metaChanged = true;
							deletedCount++;
							remainingBytes = Math.max(0.0, remainingBytes - svBytes);
						}
						remainingBytes = calcDirBytesRecursive(cacheDir);
					}

					if (metaChanged)
					{
						_cacheMetaMutex.acquire();
						saveCacheMetaLocked(cacheDir, meta);
						_cacheMetaMutex.release();
					}
				}
			}
			catch (_:Dynamic) {}

			if (onDone != null)
			{
				OnlineManager.runOnMain(function() onDone(deletedCount, remainingBytes));
			}
		});
	}

	static function deleteDirContents(dir:String)
	{
		try
		{
			for (entry in FileSystem.readDirectory(dir))
			{
				var full = dir + (dir.endsWith('/') ? '' : '/') + entry;
				if (FileSystem.isDirectory(full))
				{
					deleteDirContents(full);
					try { FileSystem.deleteDirectory(full); } catch (_:Dynamic) {}
				}
				else
				{
					try { FileSystem.deleteFile(full); } catch (_:Dynamic) {}
				}
			}
		}
		catch (_:Dynamic) {}
	}

	public static function computeFileCrc(absPath:String):String
	{
		try
		{
			var st = FileSystem.stat(absPath);
			var size:Int = st.size;
			var mtime:Float = st.mtime != null ? st.mtime.getTime() : 0;

			_cacheMutex.acquire();
			var cached = _crcCache.get(absPath);
			_cacheMutex.release();
			if (cached != null && cached.size == size && cached.mtime == mtime)
				return cached.crc;

			var crc = new Crc32();
			var input = File.read(absPath, true);
			var buf = Bytes.alloc(65536);
			var readFailed = false;
			try
			{
				while (true)
				{
					var n = input.readBytes(buf, 0, buf.length);
					if (n <= 0) break;
					crc.update(buf, 0, n);
				}
			}
			catch (_:haxe.io.Eof) {}
			catch (_:Dynamic) { readFailed = true; }
			try { input.close(); } catch (_:Dynamic) {}
			if (readFailed) return '';

			var hex = StringTools.hex(crc.get(), 8).toUpperCase();
			_cacheMutex.acquire();
			if (_crcCacheCount >= MAX_CRC_CACHE_ENTRIES)
			{
				_crcCache.clear();
				_crcCacheCount = 0;
			}
			if (!_crcCache.exists(absPath)) _crcCacheCount++;
			_crcCache.set(absPath, {size: size, mtime: mtime, crc: hex});
			_cacheMutex.release();
			return hex;
		}
		catch (_:Dynamic)
		{
			return '';
		}
	}

	static var _fileOptLocks:Map<String, Mutex> = new Map();

	static function getFileOptMutex(optAbs:String):Mutex
	{
		var key = optAbs.replace('\\', '/').toLowerCase();
		_optMutex.acquire();
		var m = _fileOptLocks.get(key);
		if (m == null)
		{
			m = new Mutex();
			_fileOptLocks.set(key, m);
		}
		_optMutex.release();
		return m;
	}

	static function needsMediaOptimization(relPath:String, origBytes:Int):Bool
	{
		var low = relPath.toLowerCase();
		if (low.endsWith('.png'))
			return !backend.optimizer.ModAssetScanner.isNoteOrUiSpriteRel(low);
		if (low.endsWith('.ogg'))
			return true;
		return false;
	}

	static var _extCharIdxMutex:Mutex = new Mutex();
	static var _extCharIdxCache:Map<String, {
		stamp:Float,
		byPngLower:Map<String, Array<{rel:String, abs:String, imageKey:String, isPixel:Bool}>>,
		byCharLower:Map<String, {pngRel:String, xmlRel:String, imageKey:String, isPixel:Bool}>
	}> = new Map();

	static function getExtremeCharIndex(srcRoot:String):{
		stamp:Float,
		byPngLower:Map<String, Array<{rel:String, abs:String, imageKey:String, isPixel:Bool}>>,
		byCharLower:Map<String, {pngRel:String, xmlRel:String, imageKey:String, isPixel:Bool}>
	}
	{
		var normRoot:String = srcRoot.replace('\\', '/');
		while (normRoot.endsWith('/')) normRoot = normRoot.substr(0, normRoot.length - 1);
		var charsDir:String = normRoot + '/characters';
		var mtime:Float = 0;
		try { if (FileSystem.exists(charsDir)) mtime = FileSystem.stat(charsDir).mtime.getTime(); } catch (_:Dynamic) {}

		_extCharIdxMutex.acquire();
		var cached = _extCharIdxCache.get(normRoot);
		if (cached != null && cached.stamp == mtime)
		{
			_extCharIdxMutex.release();
			return cached;
		}
		_extCharIdxMutex.release();

		var byPngLower:Map<String, Array<{rel:String, abs:String, imageKey:String, isPixel:Bool}>> = new Map();
		var byCharLower:Map<String, {pngRel:String, xmlRel:String, imageKey:String, isPixel:Bool}> = new Map();

		if (FileSystem.exists(charsDir) && FileSystem.isDirectory(charsDir))
		{
			var files:Array<String> = try FileSystem.readDirectory(charsDir) catch (_:Dynamic) [];
			for (f in files)
			{
				if (f == null || !f.toLowerCase().endsWith('.json')) continue;
				var absChar:String = charsDir + '/' + f;
				if (FileSystem.isDirectory(absChar)) continue;
				try
				{
					var obj:Dynamic = parseLooseJson(File.getContent(absChar));
					if (obj == null || !Reflect.hasField(obj, 'image') || !Std.isOfType(obj.image, String)) continue;
					var rawKey:String = cast obj.image;
					var k:String = rawKey.trim().replace('\\', '/');
					if (k.length == 0 || k.indexOf(',') >= 0) continue;
					if (k.toLowerCase().startsWith('images/')) k = k.substr(7);
					if (k.toLowerCase().endsWith('.png')) k = k.substr(0, k.length - 4);
					var pngRel:String = 'images/' + k + '.png';
					var xmlRel:String = 'images/' + k + '.xml';
					if (!FileSystem.exists(normRoot + '/' + pngRel) || !FileSystem.exists(normRoot + '/' + xmlRel)) continue;
					var isPix:Bool = (obj.no_antialiasing == true);
					var charRel:String = 'characters/' + f;
					var pngKeyLow:String = pngRel.toLowerCase();
					if (!byPngLower.exists(pngKeyLow)) byPngLower.set(pngKeyLow, []);
					byPngLower.get(pngKeyLow).push({rel: charRel, abs: absChar, imageKey: rawKey, isPixel: isPix});
					byCharLower.set(charRel.toLowerCase(), {pngRel: pngRel, xmlRel: xmlRel, imageKey: rawKey, isPixel: isPix});
				}
				catch (_:Dynamic) {}
			}
		}

		var built = {stamp: mtime, byPngLower: byPngLower, byCharLower: byCharLower};
		_extCharIdxMutex.acquire();
		_extCharIdxCache.set(normRoot, built);
		_extCharIdxMutex.release();
		return built;
	}

	static function isExtremeCharAtlas(srcRoot:String, relPath:String):Bool
	{
		if (srcRoot == null || srcRoot.length == 0 || relPath == null) return false;
		var normRoot = srcRoot.replace('\\', '/');
		while (normRoot.endsWith('/')) normRoot = normRoot.substr(0, normRoot.length - 1);
		var low = relPath.toLowerCase();
		if (!low.endsWith('.png') && !low.endsWith('.xml')) return false;
		var pngRelLow = low.substr(0, low.length - 4) + '.png';
		var idx = getExtremeCharIndex(normRoot);
		return idx.byPngLower.exists(pngRelLow);
	}

	static function tryPrepareExtremeCharGroup(
		srcRoot:String,
		srcAbs:String,
		relPath:String,
		optRoot:String,
		?requestedRelSet:Map<String, Bool>
	):Null<{path:String, origBytes:Int, optBytes:Int, kind:String}>
	{
		if (srcRoot == null || srcRoot.length == 0) return null;
		var normRoot = srcRoot.replace('\\', '/');
		while (normRoot.endsWith('/')) normRoot = normRoot.substr(0, normRoot.length - 1);

		var low = relPath.toLowerCase();
		var isJson = low.startsWith('characters/') && low.endsWith('.json');
		var isPng:Bool = low.endsWith('.png');
		var isXml:Bool = low.endsWith('.xml');
		if (!isJson && !isPng && !isXml) return null;

		var idx = getExtremeCharIndex(normRoot);
		var pngRel:String = null;
		var xmlRel:String = null;
		if (isJson)
		{
			var info = idx.byCharLower.get(low);
			if (info == null) return null;
			pngRel = info.pngRel;
			xmlRel = info.xmlRel;
		}
		else
		{
			var baseRel = relPath.substr(0, relPath.length - 4);
			pngRel = isPng ? relPath : (baseRel + '.png');
			xmlRel = isXml ? relPath : (baseRel + '.xml');
		}

		var refs = idx.byPngLower.get(pngRel.toLowerCase());
		if (refs == null || refs.length == 0) return null;
		for (rf in refs) if (rf.isPixel) return null; // keep pixel characters lossless via normal Sparrow pair path
		if (requestedRelSet != null)
		{
			if (!requestedRelSet.exists(pngRel.toLowerCase()) || !requestedRelSet.exists(xmlRel.toLowerCase()))
				return null;
			for (rf in refs)
				if (!requestedRelSet.exists(rf.rel.toLowerCase()))
					return null;
		}

		var pngAbs = normRoot + '/' + pngRel;
		var xmlAbs = normRoot + '/' + xmlRel;
		if (!FileSystem.exists(pngAbs) || !FileSystem.exists(xmlAbs)) return null;

		var pngRelLow = pngRel.toLowerCase();
		if (backend.optimizer.ModAssetScanner.isNoteOrUiSpriteRel(pngRelLow)) return null;
		if (pngRelLow.contains('fonts/') || pngRelLow.contains('icons/') || pngRelLow.contains('alphabet') || pngRelLow.contains('spritemap')) return null;

		var hdr = backend.optimizer.NativePngOptimizer.readPngDimensions(pngAbs);
		var maxInDim:Int = #if mobile (mobile.StorageUtil.isLowRamDevice() ? 4096 : 8192) #else 16384 #end;
		if (hdr == null || hdr.w <= 0 || hdr.h <= 0 || hdr.w > maxInDim || hdr.h > maxInDim || (1.0 * hdr.w * hdr.h) < 262144.0)
			return null;

		var optPngAbs = optRoot + '/' + pngRel;
		var optXmlAbs = optRoot + '/' + xmlRel;
		var stampPath = optPngAbs + '.extcrc';

		var crcParts:Array<String> = [computeFileCrc(pngAbs), computeFileCrc(xmlAbs)];
		for (rf in refs) crcParts.push(computeFileCrc(rf.abs));
		var expectedStamp = 'v5ext:' + crcParts.join('+');

		var reqOptAbs = optRoot + '/' + relPath;
		var reqOrigBytes = 0;
		try { reqOrigBytes = FileSystem.stat(srcAbs).size; } catch (_:Dynamic) {}

		var groupLock = getFileOptMutex(optPngAbs);
		groupLock.acquire();

		// cache hit check across PNG + XML + all referencing character JSONs (reject if stale .paircrc clobbered this slot)
		if (FileSystem.exists(optPngAbs) && FileSystem.exists(optXmlAbs) && FileSystem.exists(stampPath) && !FileSystem.exists(optPngAbs + '.paircrc'))
		{
			var allReady = true;
			for (rf in refs)
			{
				if (!FileSystem.exists(optRoot + '/' + rf.rel)) { allReady = false; break; }
			}
			if (allReady)
			{
				try
				{
					var parts = File.getContent(stampPath).trim().split('|');
					if (parts[0] == expectedStamp && FileSystem.exists(reqOptAbs))
					{
						var optSz:Int = FileSystem.stat(reqOptAbs).size;
						if (reqOrigBytes == 0 || optSz > 0)
						{
							var grpKind:String = (parts.length > 1) ? parts[1] : 'repack';
							var retKind:String = isPng ? (grpKind == 'repack' ? 'png' : grpKind) : (isXml && grpKind == 'repack' ? 'xml' : 'copy');
							groupLock.release();
							return {path: reqOptAbs, origBytes: reqOrigBytes, optBytes: optSz, kind: retKind};
						}
					}
				}
				catch (_:Dynamic) {}
			}
		}

		ensureParentDir(optPngAbs);
		ensureParentDir(optXmlAbs);
		var nonce:Int = Std.random(999999);
		var tmpPng = optPngAbs + '.etmp_' + nonce + '.png';
		var tmpXml = optXmlAbs + '.etmp_' + nonce + '.xml';
		var tmpChars:Array<{tmp:String, dst:String, ref:backend.optimizer.ModAssetScanner.CharDefRef}> = [];
		var grpKind = 'copy';

		try
		{
			File.copy(pngAbs, tmpPng);
			File.copy(xmlAbs, tmpXml);
			var charRefsForRepack:Array<backend.optimizer.ModAssetScanner.CharDefRef> = [];
			for (rf in refs)
			{
				var dstC = optRoot + '/' + rf.rel;
				ensureParentDir(dstC);
				var tmpC = dstC + '.etmp_' + nonce + '.json';
				File.copy(rf.abs, tmpC);
				var cr:backend.optimizer.ModAssetScanner.CharDefRef = {
					kind: 'psych_json',
					defPath: tmpC,
					imageKey: rf.imageKey,
					isPixel: false
				};
				charRefsForRepack.push(cr);
				tmpChars.push({tmp: tmpC, dst: dstC, ref: cr});
			}

			var origPngBytes = 0;
			try { origPngBytes = FileSystem.stat(pngAbs).size; } catch (_:Dynamic) {}
			var fakeEntry:backend.optimizer.ModAssetScanner.PngAssetEntry = {
				path: tmpPng,
				relPath: pngRel,
				sizeBytes: origPngBytes,
				width: hdr.w,
				height: hdr.h,
				colorType: hdr.colorType,
				role: CHARACTER,
				hasSparrowXml: true,
				sparrowXmlPath: tmpXml,
				isAnimateAtlas: false,
				scriptReferenced: false,
				charRefs: charRefsForRepack,
				stageRefs: []
			};

			var rp = backend.optimizer.AtlasRepacker.repackSparrowAtlas(fakeEntry, 224, 7.8, 3, true);
			if (rp != null && rp.ok && rp.repacked && rp.replaced)
			{
				grpKind = 'repack';
			}
			else
			{
				var r = backend.optimizer.NativePngOptimizer.optimizePngFile(tmpPng, 0, 0, 224, null, false, 7.8, 3);
				if (r != null && r.ok && r.replaced) grpKind = 'png';
			}

			var tmpPngSz:Int = origPngBytes;
			try { tmpPngSz = FileSystem.stat(tmpPng).size; } catch (_:Dynamic) {}
			if (origPngBytes > 0 && tmpPngSz >= origPngBytes)
			{
				try
				{
					File.copy(pngAbs, tmpPng);
					File.copy(xmlAbs, tmpXml);
					for (tc in tmpChars)
					{
						for (rf in refs)
						{
							if (optRoot + '/' + rf.rel == tc.dst)
							{
								File.copy(rf.abs, tc.tmp);
								break;
							}
						}
					}
				}
				catch (_:Dynamic) {}
				grpKind = 'copy';
			}

			_optMutex.acquire();
			try
			{
				if (FileSystem.exists(optPngAbs)) FileSystem.deleteFile(optPngAbs);
				FileSystem.rename(tmpPng, optPngAbs);
				if (FileSystem.exists(optXmlAbs)) FileSystem.deleteFile(optXmlAbs);
				FileSystem.rename(tmpXml, optXmlAbs);
				for (tc in tmpChars)
				{
					if (FileSystem.exists(tc.dst)) FileSystem.deleteFile(tc.dst);
					FileSystem.rename(tc.tmp, tc.dst);
				}
				var stalePairStamp = optPngAbs + '.paircrc';
				if (FileSystem.exists(stalePairStamp))
					try FileSystem.deleteFile(stalePairStamp) catch (_:Dynamic) {}
				File.saveContent(stampPath, expectedStamp + '|' + grpKind);
			}
			catch (_:Dynamic)
			{
				try if (FileSystem.exists(tmpPng)) FileSystem.deleteFile(tmpPng) catch (_:Dynamic) {}
				try if (FileSystem.exists(tmpXml)) FileSystem.deleteFile(tmpXml) catch (_:Dynamic) {}
				for (tc in tmpChars)
					try if (FileSystem.exists(tc.tmp)) FileSystem.deleteFile(tc.tmp) catch (_:Dynamic) {}
			}
			_optMutex.release();

			if (FileSystem.exists(reqOptAbs))
			{
				var optSz:Int = reqOrigBytes;
				try { optSz = FileSystem.stat(reqOptAbs).size; } catch (_:Dynamic) {}
				if (reqOrigBytes == 0 || optSz > 0)
				{
					var retKind:String = isPng ? (grpKind == 'repack' ? 'png' : grpKind) : (isXml && grpKind == 'repack' ? 'xml' : 'copy');
					groupLock.release();
					return {path: reqOptAbs, origBytes: reqOrigBytes, optBytes: optSz, kind: retKind};
				}
			}
		}
		catch (_:Dynamic)
		{
			try if (FileSystem.exists(tmpPng)) FileSystem.deleteFile(tmpPng) catch (_:Dynamic) {}
			try if (FileSystem.exists(tmpXml)) FileSystem.deleteFile(tmpXml) catch (_:Dynamic) {}
			for (tc in tmpChars)
				try if (FileSystem.exists(tc.tmp)) FileSystem.deleteFile(tc.tmp) catch (_:Dynamic) {}
		}

		groupLock.release();
		return null;
	}

	static function tryPrepareOptimizedSparrowPair(
		srcAbs:String,
		relPath:String,
		srcCrc:String,
		optRoot:String,
		extreme:Bool = false,
		?isolateSubdir:String
	):Null<{path:String, origBytes:Int, optBytes:Int, kind:String}>
	{
		var low = relPath.toLowerCase();
		var isPng:Bool = low.endsWith('.png');
		var isXml:Bool = low.endsWith('.xml');
		if (!isPng && !isXml) return null;

		var baseSrc = srcAbs.substr(0, srcAbs.length - 4);
		var baseRel = relPath.substr(0, relPath.length - 4);
		var pngAbs:String = isPng ? srcAbs : (baseSrc + '.png');
		var xmlAbs:String = isXml ? srcAbs : (baseSrc + '.xml');
		var pngRel:String = isPng ? relPath : (baseRel + '.png');
		var xmlRel:String = isXml ? relPath : (baseRel + '.xml');

		if (!FileSystem.exists(pngAbs) || !FileSystem.exists(xmlAbs))
			return null;

		var pngRelLow = pngRel.toLowerCase();
		if (backend.optimizer.ModAssetScanner.isNoteOrUiSpriteRel(pngRelLow)) return null;
		if (pngRelLow.contains('fonts/') || pngRelLow.contains('icons/') || pngRelLow.contains('alphabet') || pngRelLow.contains('spritemap')) return null;

		var hdr = backend.optimizer.NativePngOptimizer.readPngDimensions(pngAbs);
		var maxInDim:Int = #if mobile (mobile.StorageUtil.isLowRamDevice() ? 4096 : 8192) #else 16384 #end;
		if (hdr == null || hdr.w <= 0 || hdr.h <= 0 || hdr.w > maxInDim || hdr.h > maxInDim || (1.0 * hdr.w * hdr.h) < 262144.0)
			return null;

		var origPngBytes = 0;
		var origXmlBytes = 0;
		try { origPngBytes = FileSystem.stat(pngAbs).size; } catch (_:Dynamic) {}
		try { origXmlBytes = FileSystem.stat(xmlAbs).size; } catch (_:Dynamic) {}

		var rawOptPngAbs = optRoot + '/' + pngRel;
		if ((isolateSubdir == null || isolateSubdir.length == 0) && extreme && FileSystem.exists(rawOptPngAbs + '.extcrc'))
			isolateSubdir = '_pair';
		var pairRoot:String = (isolateSubdir != null && isolateSubdir.length > 0) ? (optRoot + '/' + isolateSubdir) : optRoot;
		var optPngAbs = pairRoot + '/' + pngRel;
		var optXmlAbs = pairRoot + '/' + xmlRel;
		var pairStampPath = optPngAbs + '.paircrc';

		var pngCrc:String = isPng ? srcCrc : computeFileCrc(pngAbs);
		var xmlCrc:String = isXml ? srcCrc : computeFileCrc(xmlAbs);
		var expectedStamp = (extreme ? 'v5pair_ext:' : 'v4pair:') + pngCrc + '+' + xmlCrc;

		var pairLock = getFileOptMutex(optPngAbs);
		pairLock.acquire();

		// cache hit check (both PNG & XML share the same verified pair stamp)
		if (FileSystem.exists(optPngAbs) && FileSystem.exists(optXmlAbs) && FileSystem.exists(pairStampPath))
		{
			try
			{
				var parts = File.getContent(pairStampPath).trim().split('|');
				if (parts[0] == expectedStamp)
				{
					var optPngSz:Int = FileSystem.stat(optPngAbs).size;
					var reqOpt:String = isPng ? optPngAbs : optXmlAbs;
					var reqOrig:Int = isPng ? origPngBytes : origXmlBytes;
					var optSz:Int = FileSystem.stat(reqOpt).size;
					if (reqOrig == 0 || optSz > 0)
					{
						// hard size guard: if optimized PNG is larger than original, revert both PNG & XML to original
						if (origPngBytes > 0 && optPngSz > origPngBytes)
						{
							pairLock.release();
							return {path: isPng ? pngAbs : xmlAbs, origBytes: reqOrig, optBytes: reqOrig, kind: 'copy'};
						}
						var cachedKind:String = isPng ? ((parts.length > 1) ? parts[1] : 'png') : ((parts.length > 1 && parts[1] == 'repack') ? 'xml' : 'copy');
						pairLock.release();
						return {path: reqOpt, origBytes: reqOrig, optBytes: optSz, kind: cachedKind};
					}
				}
			}
			catch (_:Dynamic) {}
		}

		ensureParentDir(optPngAbs);
		ensureParentDir(optXmlAbs);
		var nonce:Int = Std.random(999999);
		var tmpPng = optPngAbs + '.ptmp_' + nonce + '.png';
		var tmpXml = optXmlAbs + '.ptmp_' + nonce + '.xml';
		var pairKind = 'copy';

		var isLargeAtlas:Bool = (origPngBytes >= 3 * 1024 * 1024) || (hdr != null && hdr.w * hdr.h >= 8000000);
		acquireHeavyOptSlot(isLargeAtlas);
		try
		{
			File.copy(pngAbs, tmpPng);
			File.copy(xmlAbs, tmpXml);

			var fakeEntry:backend.optimizer.ModAssetScanner.PngAssetEntry = {
				path: tmpPng,
				relPath: pngRel,
				sizeBytes: origPngBytes,
				width: hdr.w,
				height: hdr.h,
				colorType: hdr.colorType,
				role: isProtectedPngForStreamOpt(pngRel) ? PROTECTED : GENERAL,
				hasSparrowXml: true,
				sparrowXmlPath: tmpXml,
				isAnimateAtlas: false,
				scriptReferenced: false,
				charRefs: [],
				stageRefs: []
			};

			var maxColors:Int = (extreme && !isProtectedPngForStreamOpt(pngRel)) ? 224 : 256;
			var maxErr:Float = isProtectedPngForStreamOpt(pngRel) ? 3.5 : (extreme ? 7.8 : 6.2);
			var rp = backend.optimizer.AtlasRepacker.repackSparrowAtlas(fakeEntry, maxColors, maxErr, 5, false);
			if (rp != null && rp.ok && rp.repacked && rp.replaced)
			{
				pairKind = 'repack';
			}
			else
			{
				var r = backend.optimizer.NativePngOptimizer.optimizePngFile(tmpPng, 0, 0, maxColors, null, false, maxErr, 3);
				if (r != null && r.ok && r.replaced) pairKind = 'png';
			}

			var tmpPngSz:Int = origPngBytes;
			try { tmpPngSz = FileSystem.stat(tmpPng).size; } catch (_:Dynamic) {}
			if (origPngBytes > 0 && tmpPngSz >= origPngBytes)
			{
				// never let Sparrow repacking/PNG optimization inflate the spritesheet: keep exact original pair
				try
				{
					File.copy(pngAbs, tmpPng);
					File.copy(xmlAbs, tmpXml);
				}
				catch (_:Dynamic) {}
				pairKind = 'copy';
			}

			_optMutex.acquire();
			try
			{
				if (FileSystem.exists(optPngAbs)) FileSystem.deleteFile(optPngAbs);
				FileSystem.rename(tmpPng, optPngAbs);
				if (FileSystem.exists(optXmlAbs)) FileSystem.deleteFile(optXmlAbs);
				FileSystem.rename(tmpXml, optXmlAbs);
				File.saveContent(pairStampPath, expectedStamp + '|' + pairKind);
			}
			catch (_:Dynamic)
			{
				try if (FileSystem.exists(tmpPng)) FileSystem.deleteFile(tmpPng) catch (_:Dynamic) {}
				try if (FileSystem.exists(tmpXml)) FileSystem.deleteFile(tmpXml) catch (_:Dynamic) {}
			}
			_optMutex.release();

			var reqOpt:String = isPng ? optPngAbs : optXmlAbs;
			var reqOrig:Int = isPng ? origPngBytes : origXmlBytes;
			if (FileSystem.exists(reqOpt))
			{
				var optSz:Int = reqOrig;
				try { optSz = FileSystem.stat(reqOpt).size; } catch (_:Dynamic) {}
				if (reqOrig == 0 || optSz > 0)
				{
					var retKind:String = isPng ? (pairKind == 'repack' ? 'png' : pairKind) : (pairKind == 'repack' ? 'xml' : 'copy');
					releaseHeavyOptSlot(isLargeAtlas);
					pairLock.release();
					return {path: reqOpt, origBytes: reqOrig, optBytes: optSz, kind: retKind};
				}
			}
		}
		catch (_:Dynamic)
		{
			try if (FileSystem.exists(tmpPng)) FileSystem.deleteFile(tmpPng) catch (_:Dynamic) {}
			try if (FileSystem.exists(tmpXml)) FileSystem.deleteFile(tmpXml) catch (_:Dynamic) {}
		}

		releaseHeavyOptSlot(isLargeAtlas);
		pairLock.release();
		return null;
	}

	static var _heavyOptMutex:Mutex = new Mutex();
	static var _heavyOptActive:Int = 0;

	static function acquireHeavyOptSlot(isVeryLarge:Bool)
	{
		var maxSlots:Int = (isVeryLarge || #if mobile true #else false #end) ? 1 : 2;
		while (true)
		{
			_heavyOptMutex.acquire();
			var ok:Bool = isVeryLarge ? (_heavyOptActive == 0) : (_heavyOptActive < maxSlots);
			if (ok)
			{
				_heavyOptActive++;
				_heavyOptMutex.release();
				return;
			}
			_heavyOptMutex.release();
			Sys.sleep(0.01);
		}
	}

	static function releaseHeavyOptSlot(isVeryLarge:Bool)
	{
		_heavyOptMutex.acquire();
		if (_heavyOptActive > 0) _heavyOptActive--;
		_heavyOptMutex.release();
		#if cpp
		if (isVeryLarge)
			try cpp.vm.Gc.run(false) catch (_:Dynamic) {}
		#end
	}

	public static function prepareOptimizedSkinMirror(
		srcRoot:String,
		files:Array<{rel:String, abs:String}>,
		mirrorRoot:String,
		extreme:Bool
	):Bool
	{
		#if sys
		if (files == null || files.length == 0 || mirrorRoot == null || mirrorRoot.length == 0)
			return false;
		var cleanMirror = mirrorRoot.replace('\\', '/');
		while (cleanMirror.endsWith('/')) cleanMirror = cleanMirror.substr(0, cleanMirror.length - 1);
		var cleanSrc:String = (srcRoot != null) ? srcRoot.replace('\\', '/') : '';
		while (cleanSrc.endsWith('/')) cleanSrc = cleanSrc.substr(0, cleanSrc.length - 1);

		var totalBytes:Float = 0;
		var maxMtime:Float = 0;
		for (f in files)
		{
			if (f == null || f.abs == null || !FileSystem.exists(f.abs)) continue;
			try
			{
				var st = FileSystem.stat(f.abs);
				if (st != null)
				{
					totalBytes += st.size;
					var mt:Float = (st.mtime != null) ? st.mtime.getTime() : 0;
					if (mt > maxMtime) maxMtime = mt;
				}
			}
			catch (_:Dynamic) {}
		}
		var stampFile = cleanMirror + '/.skin_opt_ready';
		var expectedStamp = (extreme ? 'ext_v1|' : 'lite_v1|') + cleanSrc.toLowerCase() + '|' + files.length + '|' + Std.string(totalBytes) + '|' + Std.string(maxMtime);
		var dirLock = getFileOptMutex(stampFile);
		dirLock.acquire();
		try
		{
			if (FileSystem.exists(stampFile))
			{
				var existing = '';
				try { existing = File.getContent(stampFile).trim(); } catch (_:Dynamic) {}
				if (existing == expectedStamp)
				{
					dirLock.release();
					return true;
				}
			}
			ensureParentDir(stampFile);

			// strip _online_skins/<skinKey>/ prefix if present so the mirror behaves as a valid standalone mod root
			inline function stripSkinPrefix(rel:String):String
			{
				var r = rel.replace('\\', '/');
				while (r.startsWith('/')) r = r.substr(1);
				if (r.toLowerCase().startsWith('_online_skins/'))
				{
					var rest = r.substr('_online_skins/'.length);
					var sl:Int = rest.indexOf('/');
					if (sl >= 0) r = rest.substr(sl + 1);
				}
				return r;
			}

			var ordered = files.copy();
			ordered.sort(function(a, b)
			{
				var aPng:Int = (a != null && a.rel != null && a.rel.toLowerCase().endsWith('.png')) ? 0 : 1;
				var bPng:Int = (b != null && b.rel != null && b.rel.toLowerCase().endsWith('.png')) ? 0 : 1;
				return aPng - bPng;
			});

			for (f in ordered)
			{
				if (f == null || f.abs == null || f.rel == null || !FileSystem.exists(f.abs) || FileSystem.isDirectory(f.abs))
					continue;
				var innerRel:String = stripSkinPrefix(f.rel);
				if (innerRel.length == 0) continue;
				var destAbs = cleanMirror + '/' + innerRel;
				var lowRel = innerRel.toLowerCase();

				if (lowRel.endsWith('.png'))
				{
					var crc:String = computeFileCrc(f.abs);
					var res = prepareOptimizedFile(f.abs, innerRel, crc, cleanMirror, false, extreme, cleanSrc);
					var outPath:String = (res != null && res.path != null && FileSystem.exists(res.path)) ? res.path.replace('\\', '/') : f.abs.replace('\\', '/');
					if (outPath.toLowerCase() != destAbs.toLowerCase())
					{
						ensureParentDir(destAbs);
						File.copy(outPath, destAbs);
					}
				}
				else
				{
					// do not overwrite XML or character JSON freshly rewritten by extreme char-group / Sparrow pair optimization
					var alreadyGeneratedByPair = FileSystem.exists(destAbs)
						&& (FileSystem.exists(destAbs + '.srccrc') || lowRel.endsWith('.xml') || lowRel.startsWith('characters/'));
					if (!alreadyGeneratedByPair)
					{
						ensureParentDir(destAbs);
						File.copy(f.abs, destAbs);
					}
				}
			}

			File.saveContent(stampFile, expectedStamp);
			dirLock.release();
			return true;
		}
		catch (e:Dynamic)
		{
			trace('[OnlineModSync] prepareOptimizedSkinMirror error: $e');
		}
		dirLock.release();
		#end
		return false;
	}

	static function isCompanionPairFullyRequested(srcAbs:String, relPath:String, requestedRelSet:Map<String, Bool>):Bool
	{
		if (requestedRelSet == null || relPath == null) return true;
		var low = relPath.toLowerCase();
		if (!low.endsWith('.png') && !low.endsWith('.xml')) return true;
		var baseLow = low.substr(0, low.length - 4);
		var baseSrc = (srcAbs != null && srcAbs.length > 4) ? srcAbs.substr(0, srcAbs.length - 4) : '';
		var hasCompanion = low.endsWith('.png')
			? (requestedRelSet.exists(baseLow + '.xml') || (baseSrc.length > 0 && FileSystem.exists(baseSrc + '.xml')))
			: (requestedRelSet.exists(baseLow + '.png') || (baseSrc.length > 0 && FileSystem.exists(baseSrc + '.png')));
		if (!hasCompanion) return true;
		return requestedRelSet.exists(baseLow + '.png') && requestedRelSet.exists(baseLow + '.xml');
	}

	static function prepareOptimizedFile(
		srcAbs:String,
		relPath:String,
		srcCrc:String,
		optRoot:String,
		isFallbackSrc:Bool = false,
		extreme:Bool = false,
		?srcRoot:String,
		allowRepack:Bool = true,
		?requestedRelSet:Map<String, Bool>
	):{path:String, origBytes:Int, optBytes:Int, kind:String}
	{
		// extreme ultra RAM mode: optimize Psych character trios only when full group is requested
		if (allowRepack && extreme && !isFallbackSrc && srcRoot != null && srcRoot.length > 0)
		{
			var extCharRes = tryPrepareExtremeCharGroup(srcRoot, srcAbs, relPath, optRoot, requestedRelSet);
			if (extCharRes != null)
				return extCharRes;
		}

		// lossless Sparrow atlas pair repacking (only when both .png and .xml are synced together)
		// isolate into _pair/ when extreme char-group declined a character atlas (e.g. sibling char JSON not requested)
		// so unscaled k=1.0 frames can never overwrite an .extcrc-owned downscaled PNG/XML
		var pairIsolate:String = null;
		if (allowRepack)
		{
			pairIsolate = (extreme && !isFallbackSrc && srcRoot != null && srcRoot.length > 0 && requestedRelSet != null && isExtremeCharAtlas(srcRoot, relPath)) ? '_pair' : null;
			var pairRes = tryPrepareOptimizedSparrowPair(srcAbs, relPath, srcCrc, optRoot, extreme, pairIsolate);
			if (pairRes != null)
				return pairRes;
		}

		var origBytes = 0;
		try { origBytes = FileSystem.stat(srcAbs).size; } catch (_:Dynamic) {}

		// in-place fast path: non-media files (JSON/XML/Lua/HX/shaders/fonts) and protected note/UI PNGs
		if (!isFallbackSrc && !needsMediaOptimization(relPath, origBytes))
			return {path: srcAbs, origBytes: origBytes, optBytes: origBytes, kind: 'copy'};

		// isolate non-repacked PNGs so they never overwrite a repacked Sparrow atlas sharing the same optRoot
		var optAbs = (allowRepack && pairIsolate == null) ? (optRoot + '/' + relPath) : (optRoot + '/_norepack/' + relPath);
		var stampPath = optAbs + '.srccrc';
		// Version.png,.ogg & video stamps (v4: / v4e: for PNG lossless+alpha fix, v3: for audio/video)
		var relLowForStamp = relPath.toLowerCase();
		var expectedStamp:String = if (relLowForStamp.endsWith('.png'))
			((extreme ? 'v4e:' : 'v4:') + srcCrc)
		else if (relLowForStamp.endsWith('.ogg') || backend.optimizer.OnlineVideoOptimizer.isVideoRelPath(relLowForStamp))
			((extreme ? 'v3e:' : 'v3:') + srcCrc)
		else
			((extreme ? 'e:' : '') + srcCrc);
		var fileLock = getFileOptMutex(optAbs);
		fileLock.acquire();

		// fast cache check (shared across concurrent guests & prewarm threads)
		if (FileSystem.exists(optAbs) && FileSystem.exists(stampPath))
		{
			try
			{
				var rawStamp = File.getContent(stampPath).trim();
				var parts = rawStamp.split('|');
				if (parts[0] == expectedStamp)
				{
					var optSz = FileSystem.stat(optAbs).size;
					if (origBytes == 0 || optSz > 0)
					{
						// hard size guard: never stream a cached optimized file that is larger than the original
						if (origBytes > 0 && optSz > origBytes)
						{
							fileLock.release();
							return {path: srcAbs, origBytes: origBytes, optBytes: origBytes, kind: 'copy'};
						}
						var cachedKind = (parts.length > 1) ? parts[1] : ((optSz < origBytes) ? (relPath.toLowerCase().endsWith('.png') ? 'png' : (relPath.toLowerCase().endsWith('.ogg') ? 'ogg' : 'copy')) : 'copy');
						fileLock.release();
						return {path: optAbs, origBytes: origBytes, optBytes: optSz, kind: cachedKind};
					}
				}
			}
			catch (_:Dynamic) {}
		}

		ensureParentDir(optAbs);
		var tmpPath = optAbs + '.opttmp_' + Std.random(999999);
		var optKind = 'copy';
		var lowForSlot = relPath.toLowerCase();
		var isHeavyMedia = lowForSlot.endsWith('.png') || lowForSlot.endsWith('.ogg');
		var isLargeMedia = isHeavyMedia && origBytes >= 3 * 1024 * 1024;
		if (isHeavyMedia) acquireHeavyOptSlot(isLargeMedia);
		try
		{
			File.copy(srcAbs, tmpPath);
			var low = lowForSlot;
			if (low.endsWith('.png'))
			{
				// never modify note skins, arrows, strums, note splashes, hold covers, or pixelUI sprites
				// so arrow frames and RGB masks stay bit-exact untouched across all players
				if (!backend.optimizer.ModAssetScanner.isNoteOrUiSpriteRel(low))
				{
					try
					{
						var maxColors:Int = (extreme && !isProtectedPngForStreamOpt(relPath)) ? 224 : 256;
						var maxErr:Float = isProtectedPngForStreamOpt(relPath) ? 3.5 : (extreme ? 7.8 : 6.2);
						var r = backend.optimizer.NativePngOptimizer.optimizePngFile(tmpPath, 0, 0, maxColors, null, false, maxErr, 3);
						if (r != null && r.ok && r.replaced) optKind = 'png';
					}
					catch (_:Dynamic) {}
				}
			}
			else if (low.endsWith('.ogg'))
			{
				try
				{
					var isSong = low.startsWith('songs/') || low.contains('/songs/')
						|| low.endsWith('/inst.ogg') || low.endsWith('/voices.ogg');
					var targetQ:Float = extreme ? (isSong ? 0.40 : 0.30) : (isSong ? 0.40 : 0.32);
					var skipKbps:Float = extreme ? (isSong ? 130.0 : 110.0) : (isSong ? 130.0 : 114.0);
					var r = backend.optimizer.NativeVorbisEncoder.optimizeOggFile(tmpPath, targetQ, skipKbps);
					if (r != null && r.ok && r.replaced) optKind = 'ogg';
				}
				catch (_:Dynamic) {}
			}

			var tmpSz:Int = origBytes;
			try { tmpSz = FileSystem.stat(tmpPath).size; } catch (_:Dynamic) {}
			if (origBytes > 0 && tmpSz >= origBytes)
			{
				// never let PNG/OGG optimization inflate a file: keep exact original bytes
				try { File.copy(srcAbs, tmpPath); } catch (_:Dynamic) {}
				optKind = 'copy';
			}

			_optMutex.acquire();
			try
			{
				if (FileSystem.exists(optAbs)) FileSystem.deleteFile(optAbs);
				FileSystem.rename(tmpPath, optAbs);
				if (FileSystem.exists(tmpPath + '.vdim'))
				{
					try { if (FileSystem.exists(optAbs + '.vdim')) FileSystem.deleteFile(optAbs + '.vdim'); } catch (_:Dynamic) {}
					try { FileSystem.rename(tmpPath + '.vdim', optAbs + '.vdim'); } catch (_:Dynamic) {}
				}
				File.saveContent(stampPath, expectedStamp + '|' + optKind);
			}
			catch (_:Dynamic)
			{
				try { if (FileSystem.exists(tmpPath)) FileSystem.deleteFile(tmpPath); } catch (_:Dynamic) {}
			}
			_optMutex.release();

			if (FileSystem.exists(optAbs))
			{
				var optSz = origBytes;
				try { optSz = FileSystem.stat(optAbs).size; } catch (_:Dynamic) {}
				if (origBytes == 0 || optSz > 0)
				{
					if (isHeavyMedia) releaseHeavyOptSlot(isLargeMedia);
					fileLock.release();
					return {path: optAbs, origBytes: origBytes, optBytes: optSz, kind: optKind};
				}
			}
		}
		catch (_:Dynamic)
		{
			try { if (FileSystem.exists(tmpPath)) FileSystem.deleteFile(tmpPath); } catch (_:Dynamic) {}
		}
		if (isHeavyMedia) releaseHeavyOptSlot(isLargeMedia);
		fileLock.release();
		return {path: srcAbs, origBytes: origBytes, optBytes: origBytes, kind: 'copy'};
	}

	static var _prewarmToken:Int = 0;

	public static function cancelPrewarm()
	{
		++_prewarmToken;
	}

	static function collectRoomSkinsSnapshot():Array<String>
	{
		var out:Array<String> = [];
		var seen:Map<String, Bool> = new Map();
		if (OnlineManager.room == null || !OnlineManager.room.allowSkins) return out;
		inline function addSk(s:String)
		{
			if (s == null) return;
			var clean = s.trim();
			if (clean.length == 0) return;
			var low = clean.toLowerCase();
			if (seen.exists(low)) return;
			seen.set(low, true);
			out.push(clean);
		}
		addSk(OnlineManager.getSkin());
		if (OnlineManager.room.members != null)
		{
			for (m in OnlineManager.room.members)
				if (m != null && !m.isSpectator && m.skin != null)
					addSk(m.skin);
		}
		return out;
	}

	public static function detectSongModchart(modFolder:String, manifest:Array<ModManifestEntry>):{hasModchart:Bool, info:String}
	{
		if (modFolder == null || manifest == null || manifest.length == 0)
			return {hasModchart: false, info: ''};
		var safeMod = sanitizeModFolder(modFolder);
		if (safeMod.length == 0) return {hasModchart: false, info: ''};
		var srcRoot = resolveHostSourceRoot(safeMod);

		var hitStrums = false;
		var hitHud = false;
		var hitTweens = false;

		for (entry in manifest)
		{
			if (entry == null || entry.p == null) continue;
			var low = entry.p.toLowerCase();
			if (low.endsWith('.xml') && low.indexOf('modchart') >= 0)
			{
				hitHud = true;
				hitStrums = true;
				continue;
			}
			if (!low.endsWith('.lua') && !low.endsWith('.hx') && !low.endsWith('.hxc')) continue;
			var abs = srcRoot + '/' + entry.p;
			if (!FileSystem.exists(abs)) continue;
			try
			{
				var st = FileSystem.stat(abs);
				if (st.size <= 0 || st.size > 512 * 1024) continue;
				var txt = File.getContent(abs);
				if (txt == null || txt.length == 0) continue;

				if (txt.indexOf('noteTweenX') >= 0 || txt.indexOf('noteTweenY') >= 0
					|| txt.indexOf('noteTweenAngle') >= 0 || txt.indexOf('noteTweenDirection') >= 0
					|| txt.indexOf('noteTweenAlpha') >= 0)
					hitTweens = true;

				if (txt.indexOf('defaultPlayerStrumX') >= 0 || txt.indexOf('defaultOpponentStrumX') >= 0
					|| txt.indexOf('defaultPlayerStrumY') >= 0 || txt.indexOf('defaultOpponentStrumY') >= 0
					|| txt.indexOf('setPropertyFromGroup(\'strumLineNotes\'') >= 0
					|| txt.indexOf('setPropertyFromGroup("strumLineNotes"') >= 0
					|| txt.indexOf('setPropertyFromGroup(\'playerStrums\'') >= 0
					|| txt.indexOf('setPropertyFromGroup("playerStrums"') >= 0
					|| txt.indexOf('setPropertyFromGroup(\'opponentStrums\'') >= 0
					|| txt.indexOf('setPropertyFromGroup("opponentStrums"') >= 0
					|| (txt.indexOf('strumLines.members') >= 0 && (txt.indexOf('.x') >= 0 || txt.indexOf('.y') >= 0 || txt.indexOf('.angle') >= 0))
					|| txt.toLowerCase().indexOf('modchart') >= 0)
					hitStrums = true;

				if (txt.indexOf('camHUD.angle') >= 0 || txt.indexOf('camHUD.x') >= 0 || txt.indexOf('camHUD.y') >= 0
					|| (txt.indexOf('doTweenAngle') >= 0 && (txt.indexOf('\'camHUD\'') >= 0 || txt.indexOf('"camHUD"') >= 0)))
					hitHud = true;

				if (hitTweens && hitStrums && hitHud) break;
			}
			catch (_:Dynamic) {}
		}

		if (!hitTweens && !hitStrums && !hitHud)
			return {hasModchart: false, info: ''};

		var tags:Array<String> = [];
		if (hitTweens || hitStrums) tags.push('Strums');
		if (hitHud) tags.push('HUD');
		return {hasModchart: true, info: 'Modchart: ' + tags.join(' + ')};
	}

	public static function prewarmHostOptimizedMirrorAsync(modFolder:String, manifest:Array<ModManifestEntry>, extreme:Bool = false)
	{
		var safeMod = sanitizeModFolder(modFolder);
		if (safeMod.length == 0 || manifest == null || manifest.length == 0) return;

		var myToken = ++_prewarmToken;
		var copyManifest = manifest.copy();
		copyManifest.sort(function(a, b)
		{
			var pa = (a != null && a.p != null) ? a.p.toLowerCase() : '';
			var pb = (b != null && b.p != null) ? b.p.toLowerCase() : '';
			function rank(lp:String):Int
			{
				if ((lp.startsWith('songs/') || lp.indexOf('/songs/') >= 0) && lp.endsWith('.ogg') && (lp.indexOf('/inst') >= 0 || lp.indexOf('/song/inst') >= 0)) return 0;
				if (lp.startsWith('characters/') || lp.indexOf('/characters/') >= 0 || lp.startsWith('images/characters/')) return 1;
				return 2;
			}
			var ra = rank(pa);
			var rb = rank(pb);
			if (ra != rb) return ra - rb;
			return (a != null ? a.s : 0) - (b != null ? b.s : 0);
		});
		var srcRoot = resolveHostSourceRoot(safeMod);
		var optRoot = getHostOptMirrorRoot(safeMod, extreme);
		ensureParentDir(optRoot + '/dummy');
		touchModCache(safeMod);

		Thread.create(function()
		{
			try
			{
				sanitizeHostOptMirror(safeMod, extreme);
				var queueMutex = new Mutex();
				var nextIdx = 0;
				var workers:Int = mobile.StorageUtil.isLowRamDevice() ? 1 : (#if mobile 2 #else 3 #end);
				var actualWorkers = Std.int(Math.min(workers, copyManifest.length));
				for (_ in 0...actualWorkers)
				{
					Thread.create(function()
					{
						try
						{
							while (_prewarmToken == myToken)
							{
								queueMutex.acquire();
								var idx = nextIdx++;
								queueMutex.release();
								if (idx >= copyManifest.length) break;
								var entry = copyManifest[idx];
								if (entry != null && isSafeRelativePath(entry.p))
								{
									var srcAbs = srcRoot + '/' + entry.p;
									var isFb = false;
									if (!FileSystem.exists(srcAbs))
									{
										var fb = _hostFallbackSources.get(entry.p);
										if (fb != null && !fb.isAsset) { srcAbs = fb.src; isFb = true; }
									}
									if (FileSystem.exists(srcAbs))
										prepareOptimizedFile(srcAbs, entry.p, entry.c, optRoot, isFb, extreme, srcRoot);
								}
							}
						}
						catch (e:Dynamic)
						{
							trace('[OnlineModSync] prewarm worker error: $e');
						}
					});
				}
			}
			catch (e:Dynamic)
			{
				trace('[OnlineModSync] prewarmHostOptimizedMirrorAsync error: $e');
			}
		});
	}

	public static function ensureHostOptimizedMirrorAsync(modFolder:String, manifest:Array<ModManifestEntry>, onDone:String->Void, extreme:Bool = false)
	{
		++_prewarmToken;
		var safeMod = sanitizeModFolder(modFolder);
		if (safeMod.length == 0 || manifest == null || manifest.length == 0)
		{
			if (onDone != null) onDone('');
			return;
		}

		var srcRoot = resolveHostSourceRoot(safeMod);
		var optRoot = getHostOptMirrorRoot(safeMod, extreme);
		ensureParentDir(optRoot + '/dummy');
		touchModCache(safeMod);

		_progMutex.acquire();
		progress = {
			active: true,
			isUploading: false,
			isOptimizing: true,
			transferId: 'host_opt',
			modFolder: safeMod,
			filesDone: 0,
			totalFiles: manifest.length,
			bytesDone: 0,
			totalBytes: manifest.length,
			sourceBytesDone: 0,
			wireBytesDone: 0,
			pngOptCount: 0,
			oggOptCount: 0,
			speedBps: 0,
			currentFile: extreme ? 'Preparing Extreme RAM mirror...' : 'Preparing Lite optimized mirror...',
			percent: 0,
			transport: ''
		};
		_progMutex.release();

		Thread.create(function()
		{
			try
			{
				sanitizeHostOptMirror(safeMod, extreme);
				var queueMutex = new Mutex();
				var nextIdx = 0;
				var doneCount = 0;
				var srcSum:Float = 0;
				var optSum:Float = 0;
				var pngCnt = 0;
				var oggCnt = 0;
				var workers:Int = mobile.StorageUtil.isLowRamDevice() ? 1 : (#if mobile 2 #else 3 #end);
				var actualWorkers = Std.int(Math.min(workers, manifest.length));
				var finishedWorkers = 0;

				for (_ in 0...actualWorkers)
				{
					Thread.create(function()
					{
						try
						{
							while (true)
							{
								queueMutex.acquire();
								var idx = nextIdx++;
								queueMutex.release();
								if (idx >= manifest.length) break;

								var entry = manifest[idx];
								var res:{path:String, origBytes:Int, optBytes:Int, kind:String} = null;
								if (entry != null && isSafeRelativePath(entry.p))
								{
									var srcAbs = srcRoot + '/' + entry.p;
									var isFb = false;
									if (!FileSystem.exists(srcAbs))
									{
										var fb = _hostFallbackSources.get(entry.p);
										if (fb != null && !fb.isAsset) { srcAbs = fb.src; isFb = true; }
									}
									if (FileSystem.exists(srcAbs))
										res = prepareOptimizedFile(srcAbs, entry.p, entry.c, optRoot, isFb, extreme, srcRoot);
								}

								queueMutex.acquire();
								doneCount++;
								if (res != null)
								{
									srcSum += res.origBytes;
									optSum += res.optBytes;
									if (res.kind == 'png') pngCnt++;
									else if (res.kind == 'ogg') oggCnt++;
								}
								var curDone = doneCount;
								var curSrc = srcSum;
								var curOpt = optSum;
								var curPng = pngCnt;
								var curOgg = oggCnt;
								queueMutex.release();

								_progMutex.acquire();
								progress.filesDone = curDone;
								progress.bytesDone = curDone;
								progress.sourceBytesDone = curSrc;
								progress.wireBytesDone = curOpt;
								progress.pngOptCount = curPng;
								progress.oggOptCount = curOgg;
								progress.currentFile = entry != null ? entry.p : '';
								progress.percent = Std.int(Math.min(100, Math.round((curDone / Math.max(1, manifest.length)) * 100)));
								_progMutex.release();
							}
						}
						catch (e:Dynamic)
						{
							trace('[OnlineModSync] host mirror worker error: $e');
						}
						queueMutex.acquire();
						finishedWorkers++;
						queueMutex.release();
					});
				}

				while (true)
				{
					queueMutex.acquire();
					var allDone = (finishedWorkers >= actualWorkers);
					queueMutex.release();
					if (allDone) break;
					Sys.sleep(0.01);
				}

				var savedPct:Int = (srcSum > 0) ? Std.int(Math.max(0, Math.round((1.0 - (optSum / srcSum)) * 100))) : 0;
				var summary = 'Host Optimized Mirror ready: ${formatBytes(srcSum)} -> ${formatBytes(optSum)} (-$savedPct% • $pngCnt PNGs, $oggCnt OGGs) [modsCache/.opt/$safeMod/]';
				lastOptSummary = summary;

				_progMutex.acquire();
				progress = makeEmptyProgress();
				_progMutex.release();

				OnlineManager.runOnMain(function()
				{
					OnlineManager.pushLocalSystemChat(summary);
					if (onDone != null) onDone(optRoot + '/');
				});
			}
			catch (e:Dynamic)
			{
				trace('[OnlineModSync] ensureHostOptimizedMirrorAsync error: $e');
				_progMutex.acquire();
				progress = makeEmptyProgress();
				_progMutex.release();
				OnlineManager.runOnMain(function()
				{
					if (onDone != null) onDone('');
				});
			}
		});
	}

	static function listAllSafeFiles(rootDir:String, relPrefix:String, out:Array<String>)
	{
		var curDir:String = relPrefix.length == 0 ? rootDir : (rootDir + '/' + relPrefix);
		var entries:Array<String> = [];
		try { entries = FileSystem.readDirectory(curDir); } catch (_:Dynamic) { return; }
		entries.sort(Reflect.compare);

		for (entry in entries)
		{
			if (entry == null || entry.length == 0 || entry.startsWith('.')) continue;
			var lowerEntry = entry.toLowerCase();
			if (relPrefix.length == 0 && (lowerEntry == 'crash' || lowerEntry == 'modsbackup' || lowerEntry == '.git' || lowerEntry == 'unused_scripts'))
				continue;

			var rel:String = relPrefix.length == 0 ? entry : (relPrefix + '/' + entry);
			var abs = rootDir + '/' + rel;

			if (FileSystem.isDirectory(abs))
				listAllSafeFiles(rootDir, rel, out);
			else if (isSafeRelativePath(rel))
				out.push(rel);
		}
	}

	static function extractQuotedStrings(content:String):Array<String>
	{
		var found:Array<String> = [];
		var seen:Map<String, Bool> = new Map();
		var i = 0;
		var len:Int = content.length;
		while (i < len)
		{
			var ch = content.charCodeAt(i);
			if (ch == 39 || ch == 34)
			{
				var quote = ch;
				var start = i + 1;
				var j = start;
				var ok = true;
				while (j < len && j - start <= 128)
				{
					var c = content.charCodeAt(j);
					if (c == 92) { j += 2; continue; }
					if (c == 10 || c == 13) { ok = false; break; }
					if (c == quote) break;
					j++;
				}
				if (ok && j < len && content.charCodeAt(j) == quote)
				{
					var tok = content.substr(start, j - start).trim();
					if (tok.length > 0 && tok.length <= 120 && !seen.exists(tok))
					{
						seen.set(tok, true);
						found.push(tok);
					}
					i = j + 1;
					continue;
				}
			}
			i++;
		}
		return found;
	}

	static function filterGlobalScriptForSong(
		content:String,
		activeSongs:Map<String, Bool>,
		activeNoteTypes:Map<String, Bool>,
		activeChars:Map<String, Bool>,
		activeStages:Map<String, Bool>,
		isHScript:Bool = false,
		?activeDiffs:Map<String, Bool>
	):String
	{
		var lines = content.replace('\r\n', '\n').replace('\r', '\n').split('\n');
		var tableMatch:Map<String, Bool> = new Map();
		var flagMatch:Map<String, Bool> = new Map();
		var volatileFlags:Map<String, Bool> = new Map();
		var songAliasVars:Map<String, Bool> = [
			'songname' => true, 'cursong' => true, 'songpath' => true,
			'songlower' => true, 'songid' => true, 'cursongid' => true, 'rawsong' => true
		];
		var diffAliasVars:Map<String, Bool> = [
			'difficultyname' => true, 'diffstr' => true, 'difflow' => true,
			'curdiff' => true, 'difficulty' => true
		];
		var stageAliasVars:Map<String, Bool> = [
			'curstage' => true, 'stagenow' => true, 'stageid' => true
		];
		var hasAnyActiveSong = false;
		if (activeSongs != null)
		{
			for (sk in activeSongs.keys())
			{
				if (sk != null && sk.trim().length > 0) { hasAnyActiveSong = true; break; }
			}
		}

		var tblRe = ~/^\s*local\s+([A-Za-z_][A-Za-z0-9_]*)\s*=\s*\{(.+)\}/;
		for (line in lines)
		{
			if (tblRe.match(line))
			{
				var varName = tblRe.matched(1);
				var body = tblRe.matched(2);
				var items = extractQuotedStrings(body);
				if (items.length > 0)
				{
					var matched = false;
					for (it in items)
					{
						var low = it.toLowerCase();
						if (activeSongs != null && (activeSongs.exists(low) || activeSongs.exists(backend.Paths.formatToSongPath(low))))
						{
							matched = true;
							break;
						}
					}
					tableMatch.set(varName, matched);
				}
			}
		}

		var loopRe = ~/ipairs\s*\(\s*([A-Za-z_][A-Za-z0-9_]*)\s*\).*?([A-Za-z_][A-Za-z0-9_]*)\s*=\s*true/;
		for (line in lines)
		{
			if (loopRe.match(line))
			{
				var tName = loopRe.matched(1);
				var fName = loopRe.matched(2);
				if (tableMatch.exists(tName))
					flagMatch.set(fName, tableMatch.get(tName));
			}
		}

		function stripOuterParens(s:String):String
		{
			var cur = s.trim();
			while (cur.length >= 2 && cur.charCodeAt(0) == 40 && cur.charCodeAt(cur.length - 1) == 41)
			{
				var depth = 0;
				var inS = false;
				var inD = false;
				var wrapsAll = true;
				var i = 0;
				while (i < cur.length)
				{
					var ch = cur.charAt(i);
					if (ch == '\\' && (inS || inD)) { i += 2; continue; }
					if (ch == "'" && !inD) inS = !inS;
					else if (ch == '"' && !inS) inD = !inD;
					else if (!inS && !inD)
					{
						if (ch == '(') depth++;
						else if (ch == ')')
						{
							depth--;
							if (depth == 0 && i < cur.length - 1) { wrapsAll = false; break; }
						}
					}
					i++;
				}
				if (wrapsAll && depth == 0) cur = cur.substr(1, cur.length - 2).trim();
				else break;
			}
			return cur;
		}

		function splitTopLevelOp(s:String, op:String):Array<String>
		{
			var parts:Array<String> = [];
			var depth = 0;
			var inS = false;
			var inD = false;
			var start = 0;
			var i = 0;
			var opLen = op.length;
			var isWordOp = (op == 'and' || op == 'or');
			inline function isIdentCh(code:Int):Bool
			{
				return (code >= 48 && code <= 57) || (code >= 65 && code <= 90) || (code >= 97 && code <= 122) || code == 95;
			}
			while (i < s.length)
			{
				var ch = s.charAt(i);
				if (ch == '\\' && (inS || inD)) { i += 2; continue; }
				if (ch == "'" && !inD) inS = !inS;
				else if (ch == '"' && !inS) inD = !inD;
				else if (!inS && !inD)
				{
					if (ch == '(') depth++;
					else if (ch == ')' && depth > 0) depth--;
					else if (depth == 0 && i + opLen <= s.length && s.substr(i, opLen) == op)
					{
						var okWord = true;
						if (isWordOp)
						{
							if (i > 0 && isIdentCh(s.charCodeAt(i - 1))) okWord = false;
							if (i + opLen < s.length && isIdentCh(s.charCodeAt(i + opLen))) okWord = false;
						}
						if (okWord)
						{
							parts.push(s.substr(start, i - start).trim());
							i += opLen;
							start = i;
							continue;
						}
					}
				}
				i++;
			}
			parts.push(s.substr(start).trim());
			return parts;
		}

		function exprMentionsAlias(expr:String, aliases:Map<String, Bool>):Bool
		{
			var n = expr.length;
			var i = 0;
			while (i < n)
			{
				var c = expr.charCodeAt(i);
				if ((c >= 65 && c <= 90) || (c >= 97 && c <= 122) || c == 95)
				{
					var st = i;
					i++;
					while (i < n)
					{
						var c2 = expr.charCodeAt(i);
						if ((c2 >= 65 && c2 <= 90) || (c2 >= 97 && c2 <= 122) || (c2 >= 48 && c2 <= 57) || c2 == 95) i++;
						else break;
					}
					if (aliases.exists(expr.substr(st, i - st).toLowerCase())) return true;
				}
				else i++;
			}
			return false;
		}

		function classifyAliasAssign(lhs:String, rhs:String)
		{
			if (lhs == null || rhs == null) return;
			var rTrim = rhs.trim();
			if (rTrim.indexOf('==') >= 0 || rTrim.indexOf('!=') >= 0 || rTrim.indexOf('~=') >= 0) return;
			if (rTrim.indexOf('&&') >= 0 || rTrim.indexOf('||') >= 0 || rTrim.indexOf('?') >= 0) return;
			var lLow = lhs.toLowerCase();
			if (rTrim.indexOf('Difficulty.getString') >= 0 || rTrim.indexOf('difficultyName') >= 0
				|| (exprMentionsAlias(rTrim, diffAliasVars) && (rTrim.indexOf('lower') >= 0 || rTrim.indexOf('trim') >= 0 || rTrim.indexOf('formatToSongPath') >= 0 || ~/^[A-Za-z_][A-Za-z0-9_]*$/.match(rTrim))))
			{
				if (lLow.indexOf('label') < 0 && lLow.indexOf('title') < 0 && lLow.indexOf('text') < 0)
					diffAliasVars.set(lLow, true);
				return;
			}
			if (rTrim.indexOf('PlayState.SONG.stage') >= 0 || rTrim.indexOf('curStage') >= 0
				|| (exprMentionsAlias(rTrim, stageAliasVars) && (rTrim.indexOf('lower') >= 0 || rTrim.indexOf('trim') >= 0 || ~/^[A-Za-z_][A-Za-z0-9_]*$/.match(rTrim))))
			{
				stageAliasVars.set(lLow, true);
				return;
			}
			if (rTrim.indexOf('PlayState.SONG.song') >= 0 || rTrim.indexOf('songPath') >= 0 || rTrim.indexOf('songName') >= 0
				|| rTrim.indexOf('formatToSongPath') >= 0 || rTrim.indexOf('normalizeSongSlug') >= 0
				|| (exprMentionsAlias(rTrim, songAliasVars) && (rTrim.indexOf('lower') >= 0 || rTrim.indexOf('trim') >= 0 || ~/^[A-Za-z_][A-Za-z0-9_]*$/.match(rTrim))))
			{
				if (lLow.indexOf('display') < 0 && lLow.indexOf('title') < 0 && lLow.indexOf('label') < 0 && lLow.indexOf('composer') < 0 && lLow.indexOf('charter') < 0)
					songAliasVars.set(lLow, true);
			}
		}

		// returns: 1 = matches active song/context, 0 = definitely OTHER song/context, -1 = unknown (keep)
		var cmpRe = ~/^([A-Za-z_][A-Za-z0-9_\.]*)\s*(==|!=|~=)\s*(['"])([^'"]*)\3$/;
		var identOnlyRe = ~/^[A-Za-z_][A-Za-z0-9_]*$/;

		function evalAtom(rawAtom:String):Int
		{
			var atom = stripOuterParens(rawAtom);
			if (atom.length == 0) return -1;

			if (atom.startsWith('!'))
			{
				var inner = evalAtom(atom.substr(1));
				return inner == -1 ? -1 : (inner == 1 ? 0 : 1);
			}
			if (atom.startsWith('not ') || atom.startsWith('not('))
			{
				var inner = evalAtom(atom.substr(3));
				return inner == -1 ? -1 : (inner == 1 ? 0 : 1);
			}
			if (atom == 'true') return 1;
			if (atom == 'false') return 0;

			if (atom.indexOf('isStoryMode') >= 0)
			{
				if (atom == 'isStoryMode' || atom == 'PlayState.isStoryMode' || atom == 'isStoryMode == true' || atom == 'PlayState.isStoryMode == true')
					return 0;
				if (atom == 'isStoryMode == false' || atom == 'PlayState.isStoryMode == false' || atom == 'isStoryMode ~= true' || atom == 'isStoryMode != true')
					return 1;
			}

			if (cmpRe.match(atom))
			{
				var lhsRaw = cmpRe.matched(1);
				var op = cmpRe.matched(2);
				var lit = cmpRe.matched(4);
				var lhsLow = lhsRaw.toLowerCase();
				var lhsLeaf = lhsLow.indexOf('.') >= 0 ? lhsLow.substr(lhsLow.lastIndexOf('.') + 1) : lhsLow;
				var isEq = (op == '==');
				var matched = -1;

				if (songAliasVars.exists(lhsLeaf))
				{
					if (lit.length == 0)
						matched = hasAnyActiveSong ? 0 : -1;
					else
					{
						var lLow = lit.toLowerCase();
						matched = (activeSongs != null && (activeSongs.exists(lLow) || activeSongs.exists(backend.Paths.formatToSongPath(lLow)))) ? 1 : 0;
					}
				}
				else if (diffAliasVars.exists(lhsLeaf) && activeDiffs != null)
				{
					var lLow = lit.trim().toLowerCase();
					if (lLow.length > 0)
						matched = (activeDiffs.exists(lLow) || activeDiffs.exists(backend.Paths.formatToSongPath(lLow))) ? 1 : 0;
				}
				else if (stageAliasVars.exists(lhsLeaf) && activeStages != null)
				{
					var lLow = lit.trim().toLowerCase();
					if (lLow.length > 0)
						matched = activeStages.exists(lLow) ? 1 : 0;
				}
				else if (lhsLeaf == 'notetype' && activeNoteTypes != null)
				{
					matched = activeNoteTypes.exists(lit.toLowerCase()) ? 1 : 0;
				}
				else if ((lhsLeaf == 'dadname' || lhsLeaf == 'boyfriendname') && activeChars != null)
				{
					var lLow = lit.toLowerCase();
					var found = false;
					for (ch in activeChars.keys())
						if (ch == lLow || ch.startsWith(lLow)) { found = true; break; }
					matched = found ? 1 : 0;
				}

				if (matched != -1)
					return isEq ? matched : (matched == 1 ? 0 : 1);
			}

			if (identOnlyRe.match(atom) && flagMatch.exists(atom) && !volatileFlags.exists(atom))
				return flagMatch.get(atom) ? 1 : 0;

			return -1;
		}

		function evalCond(rawCond:String):Int
		{
			var cond = stripOuterParens(rawCond);
			if (cond.length == 0) return -1;

			var orParts = splitTopLevelOp(cond, isHScript ? '||' : 'or');
			if (orParts.length > 1)
			{
				var anyUnknown = false;
				for (part in orParts)
				{
					var ev = evalCond(part);
					if (ev == 1) return 1;
					if (ev == -1) anyUnknown = true;
				}
				return anyUnknown ? -1 : 0;
			}
			var andParts = splitTopLevelOp(cond, isHScript ? '&&' : 'and');
			if (andParts.length > 1)
			{
				var anyUnknown = false;
				for (part in andParts)
				{
					var ev = evalCond(part);
					if (ev == 0) return 0;
					if (ev == -1) anyUnknown = true;
				}
				return anyUnknown ? -1 : 1;
			}
			return evalAtom(cond);
		}

		function foldTernaries(line:String):String
		{
			var res = line;
			if (isHScript)
			{
				var hxTernRe = ~/([A-Za-z_][A-Za-z0-9_]*)\s*\?\s*(['"])([^'"]*)\2\s*:\s*(['"])([^'"]*)\4/;
				var guard = 0;
				while (guard < 4 && hxTernRe.match(res))
				{
					guard++;
					var ev = evalAtom(hxTernRe.matched(1));
					if (ev == -1) break;
					var chosen = (ev == 1) ? (hxTernRe.matched(2) + hxTernRe.matched(3) + hxTernRe.matched(2)) : (hxTernRe.matched(4) + hxTernRe.matched(5) + hxTernRe.matched(4));
					var mp = hxTernRe.matchedPos();
					res = res.substr(0, mp.pos) + chosen + res.substr(mp.pos + mp.len);
				}
			}
			else
			{
				var luaTernRe = ~/([A-Za-z_][A-Za-z0-9_]*)\s+and\s+(['"])([^'"]*)\2\s+or\s+(['"])([^'"]*)\4/;
				var guard = 0;
				while (guard < 4 && luaTernRe.match(res))
				{
					guard++;
					var ev = evalAtom(luaTernRe.matched(1));
					if (ev == -1) break;
					var chosen = (ev == 1) ? (luaTernRe.matched(2) + luaTernRe.matched(3) + luaTernRe.matched(2)) : (luaTernRe.matched(4) + luaTernRe.matched(5) + luaTernRe.matched(4));
					var mp = luaTernRe.matchedPos();
					res = res.substr(0, mp.pos) + chosen + res.substr(mp.pos + mp.len);
				}
			}
			return res;
		}

		var assignStmtRe = ~/^(?:(?:var|local)\s+)?([A-Za-z_][A-Za-z0-9_]*)(?:\s*:\s*[A-Za-z0-9_<>]+)?\s*=\s*([^=].*?);?\s*$/;
		var runtimeFnRe = ~/^(?:local\s+)?function\s+(onBeatHit|onStepHit|onUpdate|onUpdatePost|onEvent|goodNoteHit|opponentNoteHit|noteMiss)\b/;

		function recordFlagOrAlias(stmt:String, inDefiniteScope:Bool, inRuntimeCb:Bool)
		{
			if (!assignStmtRe.match(stmt)) return;
			var lhs = assignStmtRe.matched(1);
			var rhs = assignStmtRe.matched(2).trim();
			classifyAliasAssign(lhs, rhs);
			if (inRuntimeCb || !inDefiniteScope)
			{
				if (flagMatch.exists(lhs))
					volatileFlags.set(lhs, true);
				return;
			}
			var ev = evalCond(rhs);
			if (ev != -1 && !volatileFlags.exists(lhs))
				flagMatch.set(lhs, ev == 1);
		}

		var out:Array<String> = [];

		if (isHScript)
		{
			var hStack:Array<{depth:Int, isIf:Bool, isSwitch:Bool, switchKind:String, active:Bool, taken:Bool, definite:Bool}> = [];
			var braceDepth = 0;
			var runtimeFnDepth = -1;
			var hxIfOpenRe = ~/^if\s*\((.+)\)\s*\{\s*$/;
			var hxElseIfRe = ~/^\}?\s*else\s+if\s*\((.+)\)\s*\{\s*$/;
			var hxElseRe = ~/^\}?\s*else\s*\{\s*$/;
			var hxSingleIfRe = ~/^if\s*\((.+)\)\s+([^{}]+)$/;
			var hxSwitchOpenRe = ~/^switch\s*\((.+)\)\s*\{\s*$/;
			var hxCaseRe = ~/^case\s+(.+?)\s*:(.*)$/;
			var hxDefaultRe = ~/^default\s*:(.*)$/;
			var hxStrLitRe = ~/['"]([^'"]+)['"]/g;

			function isHActive():Bool
			{
				for (f in hStack) if (!f.active) return false;
				return true;
			}
			function isHDefinite():Bool
			{
				for (f in hStack) if (!f.definite) return false;
				return true;
			}
			function stripLineComment(s:String):String
			{
				var inS = false;
				var inD = false;
				var i = 0;
				while (i < s.length - 1)
				{
					var ch = s.charAt(i);
					if (ch == '\\' && (inS || inD)) { i += 2; continue; }
					if (ch == "'" && !inD) inS = !inS;
					else if (ch == '"' && !inS) inD = !inD;
					else if (!inS && !inD && ch == '/' && s.charAt(i + 1) == '/')
						return s.substr(0, i).trim();
					i++;
				}
				return s.trim();
			}
			function countBracesOutsideStrings(s:String):{open:Int, close:Int}
			{
				var o = 0;
				var c = 0;
				var inS = false;
				var inD = false;
				var i = 0;
				while (i < s.length)
				{
					var ch = s.charAt(i);
					if (ch == '\\' && (inS || inD)) { i += 2; continue; }
					if (ch == "'" && !inD) inS = !inS;
					else if (ch == '"' && !inS) inD = !inD;
					else if (!inS && !inD)
					{
						if (ch == '{') o++;
						else if (ch == '}') c++;
					}
					i++;
				}
				return {open: o, close: c};
			}

			for (raw in lines)
			{
				var code = stripLineComment(raw);
				if (code.length == 0) continue;

				if (runtimeFnDepth < 0 && runtimeFnRe.match(code))
					runtimeFnDepth = braceDepth;

				if (hxElseIfRe.match(code))
				{
					var startsClose:Bool = code.startsWith('}');
					if (startsClose && braceDepth > 0) braceDepth--;
					while (hStack.length > 0 && hStack[hStack.length - 1].depth > braceDepth) hStack.pop();
					var ev = evalCond(hxElseIfRe.matched(1));
					if (hStack.length > 0 && hStack[hStack.length - 1].depth == braceDepth && hStack[hStack.length - 1].isIf)
					{
						var top = hStack[hStack.length - 1];
						if (top.taken) { top.active = false; top.definite = true; }
						else
						{
							top.active = (ev != 0);
							top.definite = (ev == 1);
							if (ev == 1) top.taken = true;
						}
					}
					else
					{
						hStack.push({depth: braceDepth, isIf: true, isSwitch: false, switchKind: '', active: (ev != 0), taken: (ev == 1), definite: (ev == 1)});
					}
					braceDepth++;
					continue;
				}
				else if (hxElseRe.match(code))
				{
					var startsClose:Bool = code.startsWith('}');
					if (startsClose && braceDepth > 0) braceDepth--;
					while (hStack.length > 0 && hStack[hStack.length - 1].depth > braceDepth) hStack.pop();
					if (hStack.length > 0 && hStack[hStack.length - 1].depth == braceDepth && hStack[hStack.length - 1].isIf)
					{
						var top = hStack[hStack.length - 1];
						top.active = !top.taken;
					}
					else
					{
						hStack.push({depth: braceDepth, isIf: true, isSwitch: false, switchKind: '', active: true, taken: true, definite: false});
					}
					braceDepth++;
					continue;
				}
				else if (hxSwitchOpenRe.match(code))
				{
					var swExpr = stripOuterParens(hxSwitchOpenRe.matched(1)).toLowerCase();
					var swKind = '';
					if (songAliasVars.exists(swExpr) || swExpr.indexOf('song') >= 0 || swExpr.indexOf('slug') >= 0) swKind = 'song';
					else if (diffAliasVars.exists(swExpr) || swExpr.indexOf('diff') >= 0) swKind = 'diff';
					else if (stageAliasVars.exists(swExpr) || swExpr.indexOf('stage') >= 0) swKind = 'stage';
					if (swKind.length > 0)
						hStack.push({depth: braceDepth, isIf: false, isSwitch: true, switchKind: swKind, active: false, taken: false, definite: true});
					braceDepth++;
					continue;
				}
				else if (hxCaseRe.match(code) && hStack.length > 0 && hStack[hStack.length - 1].isSwitch && hStack[hStack.length - 1].depth == braceDepth - 1)
				{
					var top = hStack[hStack.length - 1];
					var caseExpr = hxCaseRe.matched(1);
					var caseTail = hxCaseRe.matched(2).trim();
					var matchedCase = false;
					var pos = 0;
					while (hxStrLitRe.matchSub(caseExpr, pos))
					{
						var lit = hxStrLitRe.matched(1).trim().toLowerCase();
						var litNorm = backend.Paths.formatToSongPath(lit);
						if (top.switchKind == 'song')
						{
							if (activeSongs != null && (activeSongs.exists(lit) || activeSongs.exists(litNorm)))
							{
								matchedCase = true;
								break;
							}
						}
						else if (top.switchKind == 'diff')
						{
							if (activeDiffs != null && (activeDiffs.exists(lit) || activeDiffs.exists(litNorm)))
							{
								matchedCase = true;
								break;
							}
						}
						else if (top.switchKind == 'stage')
						{
							if (activeStages != null && (activeStages.exists(lit) || activeStages.exists(litNorm)))
							{
								matchedCase = true;
								break;
							}
						}
						var mp = hxStrLitRe.matchedPos();
						var __next = mp.pos + mp.len; pos = (__next > pos) ? __next : (pos + 1);
					}
					top.active = matchedCase;
					top.definite = true;
					if (matchedCase) top.taken = true;
					if (caseTail.length > 0 && isHActive())
					{
						var foldedTail = foldTernaries(caseTail);
						recordFlagOrAlias(foldedTail, isHDefinite(), runtimeFnDepth >= 0);
						out.push(foldedTail);
					}
					continue;
				}
				else if (hxDefaultRe.match(code) && hStack.length > 0 && hStack[hStack.length - 1].isSwitch && hStack[hStack.length - 1].depth == braceDepth - 1)
				{
					var top = hStack[hStack.length - 1];
					top.active = !top.taken;
					top.definite = true;
					var defTail = hxDefaultRe.matched(1).trim();
					if (defTail.length > 0 && isHActive())
					{
						var foldedDef = foldTernaries(defTail);
						recordFlagOrAlias(foldedDef, isHDefinite(), runtimeFnDepth >= 0);
						out.push(foldedDef);
					}
					continue;
				}
				else if (hxIfOpenRe.match(code))
				{
					var ev = evalCond(hxIfOpenRe.matched(1));
					hStack.push({depth: braceDepth, isIf: true, isSwitch: false, switchKind: '', active: (ev != 0), taken: (ev == 1), definite: (ev != -1)});
					braceDepth++;
					continue;
				}
				else if (code.indexOf('{') < 0 && code.indexOf('}') < 0 && hxSingleIfRe.match(code))
				{
					var ev = evalCond(hxSingleIfRe.matched(1));
					if (isHActive() && ev != 0)
					{
						var body = foldTernaries(hxSingleIfRe.matched(2).trim());
						recordFlagOrAlias(body, isHDefinite() && (ev == 1), runtimeFnDepth >= 0);
						out.push(body);
					}
					continue;
				}

				var wasActive:Bool = isHActive();
				var wasDefinite:Bool = isHDefinite();
				var br = countBracesOutsideStrings(code);
				if (wasActive && code != '{' && code != '}')
				{
					var foldedCode = foldTernaries(code);
					recordFlagOrAlias(foldedCode, wasDefinite, runtimeFnDepth >= 0);
					out.push(foldedCode);
				}
				braceDepth += br.open - br.close;
				if (braceDepth < 0) braceDepth = 0;
				if (runtimeFnDepth >= 0 && braceDepth <= runtimeFnDepth) runtimeFnDepth = -1;
				while (hStack.length > 0 && hStack[hStack.length - 1].depth >= braceDepth)
					hStack.pop();
			}
			return out.join('\n');
		}

		var stack:Array<{isIf:Bool, active:Bool, taken:Bool, definite:Bool}> = [];
		var luaRuntimeDepth = -1;
		var ifRe = ~/^if\b(.*?)\bthen\b(.*)$/;
		var elseifRe = ~/^elseif\b(.*?)\bthen\b(.*)$/;
		var elseRe = ~/^else\b/;
		var blkRe = ~/^(function\b|local\s+function\b|for\b|while\b)/;
		var endRe = ~/^end\b/;
		var endsWithEndRe = ~/\bend\b\s*$/;

		function isStackActive():Bool
		{
			for (f in stack) if (!f.active) return false;
			return true;
		}
		function isStackDefinite():Bool
		{
			for (f in stack) if (!f.definite) return false;
			return true;
		}

		for (raw in lines)
		{
			var code = raw.trim();
			var cmt = code.indexOf('--');
			if (cmt >= 0) code = code.substr(0, cmt).trim();
			if (code.length == 0) continue;

			if (luaRuntimeDepth < 0 && runtimeFnRe.match(code) && !endsWithEndRe.match(code))
				luaRuntimeDepth = stack.length;

			if (ifRe.match(code))
			{
				var cond = ifRe.matched(1);
				var tail = ifRe.matched(2).trim();
				var ev = evalCond(cond);
				if (endsWithEndRe.match(code))
				{
					if (isStackActive() && ev != 0)
					{
						var endPos = tail.lastIndexOf('end');
						var cleanTail = foldTernaries((endPos >= 0 ? tail.substr(0, endPos) : tail).trim());
						recordFlagOrAlias(cleanTail, isStackDefinite() && (ev == 1), luaRuntimeDepth >= 0);
						out.push(cleanTail);
					}
				}
				else
				{
					stack.push({isIf: true, active: (ev != 0), taken: (ev == 1), definite: (ev != -1)});
				}
				continue;
			}
			else if (elseifRe.match(code))
			{
				if (stack.length > 0 && stack[stack.length - 1].isIf)
				{
					var top = stack[stack.length - 1];
					var ev = evalCond(elseifRe.matched(1));
					if (top.taken) { top.active = false; top.definite = true; }
					else
					{
						top.active = (ev != 0);
						top.definite = (ev == 1);
						if (ev == 1) top.taken = true;
					}
				}
				continue;
			}
			else if (elseRe.match(code))
			{
				if (stack.length > 0 && stack[stack.length - 1].isIf)
				{
					var top = stack[stack.length - 1];
					top.active = !top.taken;
				}
				continue;
			}
			else if (blkRe.match(code))
			{
				if (!endsWithEndRe.match(code))
					stack.push({isIf: false, active: true, taken: false, definite: true});
				if (isStackActive()) out.push(foldTernaries(code));
				continue;
			}
			else if (endRe.match(code))
			{
				if (stack.length > 0) stack.pop();
				if (luaRuntimeDepth >= 0 && stack.length <= luaRuntimeDepth) luaRuntimeDepth = -1;
				continue;
			}

			if (isStackActive())
			{
				var folded = foldTernaries(code);
				recordFlagOrAlias(folded, isStackDefinite(), luaRuntimeDepth >= 0);
				out.push(folded);
			}
		}
		return out.join('\n');
	}

	static function collectCodenameLiteRelPaths(rootDir:String, allFiles:Array<String>, songName:String, diff:String):Array<String>
	{
		var lowerMap:Map<String, String> = new Map();
		var dirPrefixes:Map<String, Array<String>> = new Map();
		var packPrefixes:Array<String> = [''];
		var seenPack:Map<String, Bool> = ['' => true];

		for (rel in allFiles)
		{
			var low = rel.toLowerCase();
			lowerMap.set(low, rel);

			if (low.startsWith('content/'))
			{
				var rest = rel.substr(8);
				var sl = rest.indexOf('/');
				if (sl > 0)
				{
					var pref = 'content/' + rest.substr(0, sl) + '/';
					var pl = pref.toLowerCase();
					if (!seenPack.exists(pl))
					{
						seenPack.set(pl, true);
						packPrefixes.push(pref);
					}
				}
			}

			var slash = low.lastIndexOf('/');
			while (slash > 0)
			{
				var dir = low.substr(0, slash);
				var bucket = dirPrefixes.get(dir);
				if (bucket == null)
				{
					bucket = [];
					dirPrefixes.set(dir, bucket);
				}
				bucket.push(rel);
				slash = dir.lastIndexOf('/');
			}
		}

		var selected:Map<String, Bool> = new Map();
		var scriptsToScan:Array<String> = [];
		var scriptsSeen:Map<String, Bool> = new Map();
		var charsQueue:Array<String> = [];
		var charsSeen:Map<String, Bool> = new Map();
		var stagesQueue:Array<String> = [];
		var stagesSeen:Map<String, Bool> = new Map();

		function addRel(rel:String)
		{
			if (rel == null || rel.length == 0) return;
			var canonical = lowerMap.get(rel.toLowerCase());
			if (canonical != null)
			{
				selected.set(canonical, true);
				var cl = canonical.toLowerCase();
				if ((cl.endsWith('.hx') || cl.endsWith('.hxc') || cl.endsWith('.lua')) && !scriptsSeen.exists(canonical))
				{
					scriptsSeen.set(canonical, true);
					scriptsToScan.push(canonical);
				}
			}
		}

		function addAcrossPacks(subRel:String)
		{
			if (subRel == null || subRel.length == 0) return;
			for (pref in packPrefixes)
				addRel(pref + subRel);
		}

		function addDirAcrossPacks(subDir:String)
		{
			var clean = subDir.toLowerCase();
			while (clean.endsWith('/')) clean = clean.substr(0, clean.length - 1);
			for (pref in packPrefixes)
			{
				var key = (pref + clean).toLowerCase();
				var bucket = dirPrefixes.get(key);
				if (bucket != null)
					for (r in bucket) addRel(r);
			}
		}

		function addImageAcrossPacks(raw:String)
		{
			if (raw == null) return;
			var s = raw.trim().replace('\\', '/');
			while (s.startsWith('/')) s = s.substr(1);
			if (s.toLowerCase().startsWith('images/')) s = s.substr(7);
			var low = s.toLowerCase();
			if (low.endsWith('.png') || low.endsWith('.xml') || low.endsWith('.txt')) s = s.substr(0, s.length - 4);
			while (s.endsWith('/')) s = s.substr(0, s.length - 1);
			if (s.length == 0) return;

			addAcrossPacks('images/$s.png');
			addAcrossPacks('images/$s.xml');
			addAcrossPacks('images/$s.txt');
			addAcrossPacks('images/$s.json');
			for (pref in packPrefixes)
			{
				var animKey = (pref + 'images/' + s + '/animation.json').toLowerCase();
				if (lowerMap.exists(animKey))
					addDirAcrossPacks('images/$s');
			}
		}

		function addMediaAcrossPacks(raw:String, allowBareVideo:Bool = false)
		{
			if (raw == null) return;
			var s = raw.trim().replace('\\', '/');
			while (s.startsWith('/')) s = s.substr(1);
			if (s.length == 0) return;
			var sl = s.toLowerCase();
			addAcrossPacks(s);
			addImageAcrossPacks(s);

			var baseNoExt = s;
			var hasVideoExt = sl.endsWith('.mp4') || sl.endsWith('.mkv') || sl.endsWith('.mov') || sl.endsWith('.webm');
			if (sl.endsWith('.ogg') || sl.endsWith('.wav') || sl.endsWith('.mp4') || sl.endsWith('.mkv') || sl.endsWith('.mov'))
				baseNoExt = s.substr(0, s.length - 4);
			else if (sl.endsWith('.webm') || sl.endsWith('.frag') || sl.endsWith('.vert'))
				baseNoExt = s.substr(0, s.length - 5);

			addAcrossPacks('sounds/$baseNoExt.ogg');
			addAcrossPacks('sounds/$baseNoExt.wav');
			addAcrossPacks('music/$baseNoExt.ogg');
			if (allowBareVideo || hasVideoExt || sl.startsWith('videos/'))
			{
				addAcrossPacks('videos/$baseNoExt.mp4');
				addAcrossPacks('videos/$baseNoExt.webm');
				addAcrossPacks('videos/$baseNoExt.mkv');
				addAcrossPacks('videos/$baseNoExt.mov');
			}
			addAcrossPacks('shaders/$baseNoExt.frag');
			addAcrossPacks('shaders/$baseNoExt.vert');
			addAcrossPacks('fonts/$s');
			addAcrossPacks('data/$baseNoExt.xml');
			addAcrossPacks('data/$baseNoExt.json');
			addAcrossPacks('data/$baseNoExt.txt');
			addAcrossPacks('data/$baseNoExt.hx');
			addAcrossPacks('data/scripts/$baseNoExt.hx');
			addAcrossPacks('data/splashes/$baseNoExt.xml');
			addAcrossPacks('data/notes/$baseNoExt.xml');
		}

		function addChar(name:String)
		{
			if (name == null) return;
			for (part in name.split(','))
			{
				var c = part.trim();
				if (c.length == 0 || charsSeen.exists(c.toLowerCase())) continue;
				charsSeen.set(c.toLowerCase(), true);
				charsQueue.push(c);
			}
		}

		function addStage(name:String)
		{
			if (name == null) return;
			var c = name.trim();
			if (c.length == 0 || stagesSeen.exists(c.toLowerCase())) return;
			stagesSeen.set(c.toLowerCase(), true);
			stagesQueue.push(c);
		}

		// always include tiny modpack configs, multikey data, splashes, global/event/note scripts, shaders, fonts, UI & SFX
		addRel('content/order.txt');
		addAcrossPacks('icon.png');
		addAcrossPacks('data/global.hx');
		addAcrossPacks('data/multikeyData.xml');
		addAcrossPacks('data/discord.hx');
		addDirAcrossPacks('data/config');
		addDirAcrossPacks('data/events');
		addDirAcrossPacks('data/notes');
		addDirAcrossPacks('data/splashes');
		addDirAcrossPacks('data/scripts');
		addDirAcrossPacks('source');
		addDirAcrossPacks('shaders');
		addDirAcrossPacks('fonts');
		addDirAcrossPacks('images/game');
		addDirAcrossPacks('sounds');
		for (pref in packPrefixes)
		{
			var topDataFiles = dirPrefixes.get((pref + 'data').toLowerCase());
			if (topDataFiles != null)
			{
				for (df in topDataFiles)
				{
					var subDf = df.substr(pref.length);
					if (subDf.indexOf('/', 5) < 0)
						addRel(df);
				}
			}
		}

		var normSlug = songName != null ? backend.Paths.formatToSongPath(songName) : '';
		var rawLower = songName != null ? songName.trim().toLowerCase() : '';
		var diffLow = (diff != null && diff.trim().length > 0) ? diff.trim().toLowerCase() : 'normal';
		var chartFiles:Array<String> = [];

		// include global songs/*.hx + all files for THIS selected song across root & content/*/
		for (rel in allFiles)
		{
			var low = rel.toLowerCase();
			var sub = low;
			if (low.startsWith('content/'))
			{
				var r1 = low.substr(8);
				var sl1 = r1.indexOf('/');
				if (sl1 > 0) sub = r1.substr(sl1 + 1);
			}
			if (!sub.startsWith('songs/')) continue;
			var afterSongs = sub.substr(6);
			var sl2 = afterSongs.indexOf('/');
			if (sl2 < 0)
			{
				// global song script in songs/*.hx
				if (afterSongs.endsWith('.hx') || afterSongs.endsWith('.hxc'))
					addRel(rel);
				continue;
			}
			var folder = afterSongs.substr(0, sl2);
			if (folder != rawLower && backend.Paths.formatToSongPath(folder) != normSlug)
				continue;

			var inner = afterSongs.substr(sl2 + 1);
			if (inner.startsWith('charts/') && inner.endsWith('.json'))
			{
				var fname = inner.substr(inner.lastIndexOf('/') + 1);
				if (fname == '$diffLow.json' || fname == '${backend.Paths.formatToSongPath(diffLow)}.json')
				{
					addRel(rel);
					chartFiles.push(rel);
				}
			}
			else
			{
				addRel(rel);
				if (inner.endsWith('.json') && inner.indexOf('event') >= 0)
					chartFiles.push(rel);
			}
		}

		// fallback: if exact difficulty chart wasn't matched, include all charts/*.json inside this song folder
		if (chartFiles.length == 0)
		{
			for (rel in allFiles)
			{
				var low = rel.toLowerCase();
				var sub = low;
				if (low.startsWith('content/'))
				{
					var r1 = low.substr(8);
					var sl1 = r1.indexOf('/');
					if (sl1 > 0) sub = r1.substr(sl1 + 1);
				}
				if (!sub.startsWith('songs/')) continue;
				var afterSongs = sub.substr(6);
				var sl2 = afterSongs.indexOf('/');
				if (sl2 <= 0) continue;
				var folder = afterSongs.substr(0, sl2);
				if (folder != rawLower && backend.Paths.formatToSongPath(folder) != normSlug) continue;
				var inner = afterSongs.substr(sl2 + 1);
				if (inner.startsWith('charts/') && inner.endsWith('.json'))
				{
					addRel(rel);
					chartFiles.push(rel);
				}
			}
		}

		// include Freeplay song icon & loadingScreen declared in Codename meta.json / freeplaySongs.json
		var metaCandidates:Array<String> = [];
		var cneSongNames:Map<String, Bool> = new Map();
		var cneSongSlugs:Map<String, Bool> = new Map();
		if (rawLower != null && rawLower.length > 0) cneSongNames.set(rawLower, true);
		if (normSlug != null && normSlug.length > 0) cneSongSlugs.set(normSlug, true);
		for (k in selected.keys())
		{
			var kl = k.toLowerCase();
			if (kl.endsWith('/meta.json') || kl.endsWith('/meta-' + diffLow + '.json'))
				metaCandidates.push(k);
		}
		var hasExplicitLoadingScreen = false;
		for (k in metaCandidates)
		{
			try
			{
				var metaObj:Dynamic = Json.parse(CoolUtil.stripBom(File.getContent(rootDir + '/' + k)));
				if (metaObj != null)
				{
					if (metaObj.name != null)
					{
						var mn = Std.string(metaObj.name).trim();
						if (mn.length > 0)
						{
							cneSongNames.set(mn.toLowerCase(), true);
							cneSongSlugs.set(backend.Paths.formatToSongPath(mn), true);
						}
					}
					if (metaObj.displayName != null)
					{
						var md = Std.string(metaObj.displayName).trim();
						if (md.length > 0)
						{
							cneSongNames.set(md.toLowerCase(), true);
							cneSongSlugs.set(backend.Paths.formatToSongPath(md), true);
						}
					}
					if (metaObj.icon != null)
					{
						var ic = Std.string(metaObj.icon).trim();
						if (ic.length > 0)
						{
							addImageAcrossPacks('icons/$ic');
							addImageAcrossPacks('icons/icon-$ic');
						}
					}
					var metaLs:Dynamic = Reflect.field(metaObj, 'loadingScreen');
					if (metaLs == null && metaObj.customValues != null)
						metaLs = Reflect.field(metaObj.customValues, 'loadingScreen');
					if (metaLs != null)
					{
						var lsStr = Std.string(metaLs).trim();
						if (lsStr.length > 0)
						{
							hasExplicitLoadingScreen = true;
							addImageAcrossPacks(lsStr.startsWith('loading/') ? lsStr : ('loading/' + lsStr));
						}
					}
				}
			}
			catch (_:Dynamic) {}
		}
		for (rel in allFiles)
		{
			var rl = rel.toLowerCase();
			if (rl == 'data/freeplaysongs.json' || rl.endsWith('/data/freeplaysongs.json'))
			{
				addRel(rel);
				try
				{
					var fpParsed:Dynamic = Json.parse(CoolUtil.stripBom(File.getContent(rootDir + '/' + rel)));
					var cats:Array<Dynamic> = (fpParsed != null && fpParsed.categories != null && Std.isOfType(fpParsed.categories, Array))
						? cast fpParsed.categories : null;
					if (cats != null)
					{
						for (cat in cats)
						{
							if (cat == null || cat.songs == null || !Std.isOfType(cat.songs, Array)) continue;
							for (sObj in (cast cat.songs : Array<Dynamic>))
							{
								if (sObj == null || sObj.name == null) continue;
								var sn = Std.string(sObj.name).trim();
								var snLow = sn.toLowerCase();
								var snSlug = backend.Paths.formatToSongPath(sn);
								if (!cneSongNames.exists(snLow) && !cneSongSlugs.exists(snSlug)) continue;
								var lsVal:Dynamic = Reflect.field(sObj, 'loadingScreen');
								if (lsVal != null)
								{
									var lsStr2 = Std.string(lsVal).trim();
									if (lsStr2.length > 0)
									{
										hasExplicitLoadingScreen = true;
										addImageAcrossPacks(lsStr2.startsWith('loading/') ? lsStr2 : ('loading/' + lsStr2));
									}
								}
							}
						}
					}
				}
				catch (_:Dynamic) {}
			}
		}
		if (!hasExplicitLoadingScreen && rawLower != null && rawLower.length > 0)
			addImageAcrossPacks('loading/' + rawLower);

		for (cRel in chartFiles)
		{
			try
			{
				var rawTxt = CoolUtil.stripBom(File.getContent(rootDir + '/' + cRel));
				var parsed:Dynamic = Json.parse(rawTxt);
				if (parsed == null) continue;
				if (parsed.stage != null) addStage(Std.string(parsed.stage));
				if (Std.isOfType(parsed.strumLines, Array))
				{
					for (sl in (cast parsed.strumLines : Array<Dynamic>))
					{
						if (sl != null && Std.isOfType(sl.characters, Array))
						{
							for (ch in (cast sl.characters : Array<Dynamic>))
								if (ch != null) addChar(Std.string(ch));
						}
					}
				}
				if (Std.isOfType(parsed.events, Array))
				{
					for (ev in (cast parsed.events : Array<Dynamic>))
					{
						if (ev != null && ev.name != null && Std.isOfType(ev.params, Array))
						{
							var evName = Std.string(ev.name).toLowerCase();
							var params:Array<Dynamic> = cast ev.params;
							if (evName.indexOf('character') >= 0)
							{
								for (pm in params)
									if (Std.isOfType(pm, String)) addChar(Std.string(pm));
							}
							else if (evName.indexOf('stage') >= 0)
							{
								for (pm in params)
									if (Std.isOfType(pm, String)) addStage(Std.string(pm));
							}
							else if (evName.indexOf('video') >= 0 || evName.indexOf('cutscene') >= 0 || evName.indexOf('movie') >= 0 || evName.indexOf('sound') >= 0 || evName.indexOf('image') >= 0)
							{
								var isVidEv = (evName.indexOf('video') >= 0 || evName.indexOf('cutscene') >= 0 || evName.indexOf('movie') >= 0);
								for (pm in params)
									if (Std.isOfType(pm, String)) addMediaAcrossPacks(Std.string(pm), isVidEv);
							}
						}
					}
				}
				// also parse legacy / Voiid chronicles LE_events.json (song.events: [[name, time, arg1, arg2],...])
				var leEvents:Dynamic = (parsed.song != null && parsed.song.events != null) ? parsed.song.events : null;
				if (Std.isOfType(leEvents, Array))
				{
					for (row in (cast leEvents : Array<Dynamic>))
					{
						if (Std.isOfType(row, Array))
						{
							var arr:Array<Dynamic> = cast row;
							if (arr.length >= 3 && arr[0] != null)
							{
								var en = Std.string(arr[0]).toLowerCase();
								if (en.indexOf('character') >= 0)
								{
									for (idx in 2...arr.length)
										if (Std.isOfType(arr[idx], String)) addChar(Std.string(arr[idx]));
								}
								else if (en.indexOf('stage') >= 0 && Std.isOfType(arr[2], String))
								{
									addStage(Std.string(arr[2]));
								}
							}
						}
					}
				}
			}
			catch (_:Dynamic) {}
		}

		// iteratively resolve XML stages, XML characters, and HScript asset references
		var stageCursor = 0;
		var charCursor = 0;
		var scriptCursor = 0;
		var passes = 0;
		var spriteAttrRe = ~/\bsprite\s*=\s*["']([^"']+)["']/gi;
		var folderAttrRe = ~/\bfolder\s*=\s*["']([^"']+)["']/gi;
		var iconAttrRe = ~/\bicon\s*=\s*["']([^"']+)["']/gi;
		var goCharAttrRe = ~/\bgameOverChar\s*=\s*["']([^"']+)["']/gi;

		while (passes < 6 && (stageCursor < stagesQueue.length || charCursor < charsQueue.length || scriptCursor < scriptsToScan.length))
		{
			passes++;

			while (stageCursor < stagesQueue.length)
			{
				var stName = stagesQueue[stageCursor++];
				addAcrossPacks('data/stages/$stName.xml');
				addAcrossPacks('data/stages/$stName.hx');
				addAcrossPacks('data/stages/$stName.hxc');
				addDirAcrossPacks('data/stages/$stName');
				addDirAcrossPacks('images/stages/$stName');
				addDirAcrossPacks('images/$stName');
				for (pref in packPrefixes)
				{
					var xmlRel = lowerMap.get((pref + 'data/stages/$stName.xml').toLowerCase());
					if (xmlRel == null) continue;
					try
					{
						var xmlTxt = File.getContent(rootDir + '/' + xmlRel);
						var folderPrefix = '';
						if (folderAttrRe.match(xmlTxt))
						{
							folderPrefix = folderAttrRe.matched(1).trim().replace('\\', '/');
							if (folderPrefix.length > 0 && !folderPrefix.endsWith('/')) folderPrefix += '/';
						}
						var pos = 0;
						while (spriteAttrRe.matchSub(xmlTxt, pos))
						{
							var sp = spriteAttrRe.matched(1).trim();
							if (sp.length > 0)
							{
								addImageAcrossPacks(folderPrefix + sp);
								addImageAcrossPacks(sp);
							}
							var mp = spriteAttrRe.matchedPos();
							var __next = mp.pos + mp.len; pos = (__next > pos) ? __next : (pos + 1);
						}
					}
					catch (_:Dynamic) {}
				}
			}

			while (charCursor < charsQueue.length)
			{
				var chName = charsQueue[charCursor++];
				addAcrossPacks('data/characters/$chName.xml');
				addAcrossPacks('data/characters/$chName.hx');
				addAcrossPacks('data/characters/$chName.hxc');
				addImageAcrossPacks('characters/$chName');
				addImageAcrossPacks('icons/$chName');
				addImageAcrossPacks('icons/icon-$chName');

				for (pref in packPrefixes)
				{
					var xmlRel = lowerMap.get((pref + 'data/characters/$chName.xml').toLowerCase());
					if (xmlRel == null) continue;
					try
					{
						var xmlTxt = File.getContent(rootDir + '/' + xmlRel);
						if (spriteAttrRe.match(xmlTxt))
						{
							var sp = spriteAttrRe.matched(1).trim();
							if (sp.length > 0)
							{
								addImageAcrossPacks('characters/$sp');
								addImageAcrossPacks(sp);
							}
						}
						if (iconAttrRe.match(xmlTxt))
						{
							var ic = iconAttrRe.matched(1).trim();
							if (ic.length > 0)
							{
								addImageAcrossPacks('icons/$ic');
								addImageAcrossPacks('icons/icon-$ic');
							}
						}
						if (goCharAttrRe.match(xmlTxt))
						{
							var gc = goCharAttrRe.matched(1).trim();
							if (gc.length > 0) addChar(gc);
						}
					}
					catch (_:Dynamic) {}
				}
			}

			// strips StoryMode-only blocks
			// so online matches never download unused 20-50 MB credits/story cutscenes
			function stripStoryOnlyCodenameBlocks(src:String):String
			{
				if (src == null || src.indexOf('isStoryMode') < 0) return src;
				var out = new StringBuf();
				var i = 0;
				var n:Int = src.length;
				var fnRe = ~/\bfunction\s+[A-Za-z0-9_]+\s*\([^)]*\)(?:\s*:\s*[A-Za-z0-9_<>.\s]+)?\s*\{/g;
				var storyGuardRe = ~/!\s*(?:PlayState\s*\.\s*)?isStoryMode\b/;
				while (i < n)
				{
					if (fnRe.matchSub(src, i))
					{
						var mp = fnRe.matchedPos();
						if (mp.pos > i) out.add(src.substr(i, mp.pos - i));
						var bodyStart:Int = mp.pos + mp.len;
						var cur:Int = bodyStart;
						var depth = 1;
						var inQ = 0;
						while (cur < n && depth > 0)
						{
							var ch = src.fastCodeAt(cur);
							if (inQ != 0)
							{
								if (ch == 92) cur++;
								else if (ch == inQ) inQ = 0;
							}
							else
							{
								if (ch == 39 || ch == 34) inQ = ch;
								else if (ch == 123) depth++; // '{'
								else if (ch == 125) depth--; // '}'
							}
							cur++;
						}
						var bodyLen:Int = cur - 1 - bodyStart;
						if (bodyLen < 0) bodyLen = 0;
						var bodyStr = src.substr(bodyStart, bodyLen);
						var headSlice = bodyStr.length > 420 ? bodyStr.substr(0, 420) : bodyStr;
						if (storyGuardRe.match(headSlice) && headSlice.indexOf('return') >= 0)
						{
							// function immediately returns when not in Story mode -> unreachable in online
						}
						else
						{
							out.add(src.substr(mp.pos, cur - mp.pos));
						}
						i = cur;
					}
					else
					{
						out.add(src.substr(i));
						break;
					}
				}
				return out.toString();
			}

			var cneVideoCallHeadRe = ~/(?:Paths\s*\.\s*videos?|VideoCutscene|FlxVideoSprite|startVideo|playVideo|makeVideo\w*|loadVideo\w*|cutsceneVideo)\s*\(/gi;
			while (scriptCursor < scriptsToScan.length)
			{
				var scRel = scriptsToScan[scriptCursor++];
				try
				{
					var rawContent = File.getContent(rootDir + '/' + scRel);
					var scLow = scRel.toLowerCase();
					var isSongLocalScript = (normSlug.length > 0 && (scLow.indexOf('songs/$normSlug/') >= 0 || scLow.indexOf('songs/$rawLower/') >= 0));
					var content = isSongLocalScript ? rawContent : stripStoryOnlyCodenameBlocks(rawContent);

					// explicit video calls (e.g. Paths.video("intro"), new VideoCutscene(...)) allow bare video names
					var vp = 0;
					while (cneVideoCallHeadRe.matchSub(content, vp))
					{
						var vmp = cneVideoCallHeadRe.matchedPos();
						var argStart:Int = vmp.pos + vmp.len;
						var cur:Int = argStart;
						var depth = 1;
						var inQ = 0;
						var scanLim = Std.int(Math.min(content.length, argStart + 512));
						while (cur < scanLim && depth > 0)
						{
							var ch:Int = content.fastCodeAt(cur);
							if (inQ != 0)
							{
								if (ch == 92) cur++;
								else if (ch == inQ) inQ = 0;
							}
							else
							{
								if (ch == 39 || ch == 34) inQ = ch;
								else if (ch == 40) depth++;
								else if (ch == 41) depth--;
								else if (ch == 10 || ch == 13) break;
							}
							cur++;
						}
						var argEnd:Int = (depth == 0) ? (cur - 1) : cur;
						if (argEnd > argStart)
						{
							for (vTok in extractQuotedStrings(content.substr(argStart, argEnd - argStart)))
								if (vTok != null && vTok.trim().length > 0) addMediaAcrossPacks(vTok, true);
						}
						vp = argEnd > vmp.pos ? argEnd : (vmp.pos + vmp.len);
					}

					for (tok in extractQuotedStrings(content))
						addMediaAcrossPacks(tok, false);

					var dynImgRe = ~/(?:getSparrowAtlas|image|loadGraphic|precacheImage|loadFrames)\s*\(\s*["']([A-Za-z0-9_\/-]{2,})["']\s*\+/gi;
					var dPos = 0;
					var dynPrefs:Array<String> = [];
					while (dynImgRe.matchSub(content, dPos))
					{
						var pRaw = dynImgRe.matched(1).trim().replace('\\', '/').toLowerCase();
						while (pRaw.startsWith('/')) pRaw = pRaw.substr(1);
						if (pRaw.startsWith('images/')) pRaw = pRaw.substr(7);
						if (pRaw.length >= 2 && !dynPrefs.contains(pRaw))
							dynPrefs.push(pRaw);
						var mp = dynImgRe.matchedPos();
						var __next = mp.pos + mp.len; dPos = (__next > dPos) ? __next : (dPos + 1);
					}
					if (dynPrefs.length > 0)
					{
						for (rel in allFiles)
						{
							var lowR = rel.toLowerCase();
							var imgPos = lowR.indexOf('images/');
							if (imgPos < 0) continue;
							var afterImg = lowR.substr(imgPos + 7);
							for (dp in dynPrefs)
							{
								if (!afterImg.startsWith(dp)) continue;
								var tail = afterImg.substr(dp.length);
								var dotIdx = tail.lastIndexOf('.');
								var stemTail = (dotIdx >= 0) ? tail.substr(0, dotIdx) : tail;
								if (stemTail.length > 0 && stemTail.length <= 4 && ~/^[0-9_-]+$/.match(stemTail))
									addRel(rel);
							}
						}
					}
				}
				catch (_:Dynamic) {}
			}
		}

		var out:Array<String> = [];
		for (k in selected.keys()) out.push(k);
		out.sort(Reflect.compare);
		return out;
	}

	static function collectVSliceModularLiteRelPaths(rootDir:String, allFiles:Array<String>, songName:String, diff:String, ?voiceTrack:String = ''):Array<String>
	{
		var lowerMap:Map<String, String> = new Map();
		var dirBuckets:Map<String, Array<String>> = new Map();
		var subPrefixes:Array<String> = ['', 'shared/', 'preload/', '_merge/'];
		for (rel in allFiles)
		{
			var low = rel.toLowerCase();
			lowerMap.set(low, rel);
			var slash = low.lastIndexOf('/');
			while (slash > 0)
			{
				var d = low.substr(0, slash);
				var b = dirBuckets.get(d);
				if (b == null) { b = []; dirBuckets.set(d, b); }
				b.push(rel);
				slash = d.lastIndexOf('/');
			}
		}

		var selected:Map<String, Bool> = new Map();
		var scanQueue:Array<String> = [];
		var scanned:Map<String, Bool> = new Map();
		var charsQueue:Array<String> = [];
		var charsSeen:Map<String, Bool> = new Map();
		var stagesQueue:Array<String> = [];
		var stagesSeen:Map<String, Bool> = new Map();

		function stripKnownPrefix(low:String):String
		{
			var out = low;
			for (sp in subPrefixes)
			{
				if (sp.length > 0 && out.startsWith(sp))
				{
					out = out.substr(sp.length);
					break;
				}
			}
			return out;
		}

		function addRel(rel:String, scanText:Bool = true)
		{
			if (rel == null || rel.length == 0) return;
			var canon = lowerMap.get(rel.toLowerCase());
			if (canon == null) return;
			selected.set(canon, true);
			var cl = canon.toLowerCase();
			if (scanText && (cl.endsWith('.hxc') || cl.endsWith('.hx') || cl.endsWith('.json') || cl.endsWith('.lua')) && !scanned.exists(canon))
			{
				scanned.set(canon, true);
				scanQueue.push(canon);
			}
		}

		function addDir(subDir:String, scanText:Bool = true)
		{
			var clean = subDir.replace('\\', '/').toLowerCase();
			while (clean.startsWith('/')) clean = clean.substr(1);
			while (clean.endsWith('/')) clean = clean.substr(0, clean.length - 1);
			for (sp in subPrefixes)
			{
				var b = dirBuckets.get((sp + clean).toLowerCase());
				if (b != null)
					for (r in b) addRel(r, scanText);
			}
		}

		inline function alnumOnly(str:String):String
		{
			if (str == null) return '';
			var sb = new StringBuf();
			var l = str.toLowerCase();
			for (i in 0...l.length)
			{
				var c = l.charCodeAt(i);
				if ((c >= 97 && c <= 122) || (c >= 48 && c <= 57)) sb.addChar(c);
			}
			return sb.toString();
		}

		var charDirNames:Map<String, String> = new Map();
		var stageDirNames:Map<String, String> = new Map();
		var charRootFiles:Map<String, Array<String>> = new Map();
		var stageRootFiles:Map<String, Array<String>> = new Map();
		for (rel in allFiles)
		{
			var sub = stripKnownPrefix(rel.toLowerCase());
			if (sub.startsWith('gameplay/characters/'))
			{
				var rest = sub.substr(20);
				var sl = rest.indexOf('/');
				if (sl > 0) charDirNames.set(rest.substr(0, sl), 'gameplay/characters/' + rest.substr(0, sl));
				else
				{
					var dot = rest.lastIndexOf('.');
					var st = dot > 0 ? rest.substr(0, dot) : rest;
					var arr = charRootFiles.get(st);
					if (arr == null) { arr = []; charRootFiles.set(st, arr); }
					arr.push(rel);
				}
			}
			else if (sub.startsWith('gameplay/stages/'))
			{
				var rest = sub.substr(16);
				var sl = rest.indexOf('/');
				if (sl > 0) stageDirNames.set(rest.substr(0, sl), 'gameplay/stages/' + rest.substr(0, sl));
				else
				{
					var dot = rest.lastIndexOf('.');
					var st = dot > 0 ? rest.substr(0, dot) : rest;
					var arr = stageRootFiles.get(st);
					if (arr == null) { arr = []; stageRootFiles.set(st, arr); }
					arr.push(rel);
				}
			}
		}

		function queueChar(name:String)
		{
			if (name == null) return;
			var k = name.trim().toLowerCase();
			if (k.length == 0 || charsSeen.exists(k)) return;
			charsSeen.set(k, true);
			charsQueue.push(k);
		}

		function queueStage(name:String)
		{
			if (name == null) return;
			var k = name.trim().toLowerCase();
			if (k.length == 0 || stagesSeen.exists(k)) return;
			stagesSeen.set(k, true);
			stagesQueue.push(k);
			var mapped = backend.VSliceModCompat.mapVSliceStage(k);
			if (mapped != null && mapped.length > 0 && !stagesSeen.exists(mapped.toLowerCase()))
			{
				stagesSeen.set(mapped.toLowerCase(), true);
				stagesQueue.push(mapped.toLowerCase());
			}
		}

		// Core compact V-Slice 0.8+ modular runtime directories and root helpers
		addRel('_polymod_meta.json', false);
		addRel('_polymod_icon.png', false);
		addRel('pack.json', false);
		addRel('pack.png', false);
		for (d in ['shaders', '_merge', 'gameplay/general', 'gameplay/notekinds', 'gameplay/notestyles', 'gameplay/playable-characters', 'gameplay/sounds', 'ui/editors/chart-editor/events', 'ui/substate'])
			addDir(d, true);
		for (rel in allFiles)
		{
			var low = rel.toLowerCase();
			if (low.indexOf('/') < 0 && (low.endsWith('.hxc') || low.endsWith('.hx')))
				addRel(rel, true);
		}

		// Match song folder(s) under gameplay/songs/<folder>/
		var normSlug = songName != null ? backend.Paths.formatToSongPath(songName) : '';
		var rawLower = songName != null ? songName.trim().toLowerCase() : '';
		var alnumSlug = alnumOnly(songName);
		var matchedSlugs:Map<String, Bool> = new Map();
		if (normSlug.length > 0) matchedSlugs.set(normSlug, true);
		if (rawLower.length > 0) matchedSlugs.set(rawLower, true);

		for (rel in allFiles)
		{
			var sub = stripKnownPrefix(rel.toLowerCase());
			if (!sub.startsWith('gameplay/songs/') || !sub.endsWith('.json') || sub.indexOf('metadata') < 0) continue;
			var rest = sub.substr(15);
			var sl = rest.indexOf('/');
			if (sl <= 0) continue;
			var folder = rest.substr(0, sl);
			if (folder == rawLower || backend.Paths.formatToSongPath(folder) == normSlug || (alnumSlug.length > 0 && alnumOnly(folder) == alnumSlug))
			{
				matchedSlugs.set(folder, true);
				continue;
			}
			try
			{
				var metaObj = parseLooseJson(File.getContent(rootDir + '/' + rel));
				if (metaObj != null && metaObj.songName != null)
				{
					var dn = Std.string(metaObj.songName).trim();
					if (dn.toLowerCase() == rawLower || backend.Paths.formatToSongPath(dn) == normSlug || (alnumSlug.length > 0 && alnumOnly(dn) == alnumSlug))
						matchedSlugs.set(folder, true);
				}
			}
			catch (_:Dynamic) {}
		}

		var normDiffLow:String = (diff != null) ? diff.trim().toLowerCase() : '';
		var normVtLow:String = (voiceTrack != null) ? voiceTrack.trim().toLowerCase() : '';
		var activeVar = '';
		if (normDiffLow == 'erect' || normDiffLow == 'nightmare') activeVar = 'erect';
		else if (normVtLow.length > 0) activeVar = normVtLow;
		else if (normDiffLow.length > 0 && normDiffLow != 'easy' && normDiffLow != 'normal' && normDiffLow != 'hard') activeVar = normDiffLow;

		// Collect known other variations inside matched song folder(s)
		var knownOtherVars:Array<String> = [];
		var varSeen:Map<String, Bool> = new Map();
		var matchedSongFiles:Array<String> = [];
		var hasVarMeta = false;
		for (rel in allFiles)
		{
			var sub = stripKnownPrefix(rel.toLowerCase());
			if (!sub.startsWith('gameplay/songs/')) continue;
			var rest = sub.substr(15);
			var sl = rest.indexOf('/');
			if (sl <= 0) continue;
			var folder = rest.substr(0, sl);
			if (!matchedSlugs.exists(folder) && !matchedSlugs.exists(backend.Paths.formatToSongPath(folder))) continue;
			matchedSongFiles.push(rel);
			var fName = rest.substr(sl + 1);
			if (fName.indexOf('/') < 0 && fName.endsWith('.json'))
			{
				var mIdx = fName.indexOf('-metadata-');
				if (mIdx > 0)
				{
					var vName = fName.substr(mIdx + 10, fName.length - (mIdx + 10) - 5);
					if (vName.length > 0)
					{
						if (vName == activeVar) hasVarMeta = true;
						if (!varSeen.exists(vName)) { varSeen.set(vName, true); knownOtherVars.push(vName); }
					}
				}
			}
		}
		if (activeVar.length > 0 && activeVar != 'erect' && !hasVarMeta) activeVar = '';
		var otherVars = knownOtherVars.filter(function(v) return v != activeVar);

		function isOtherVarFile(fileNameLow:String):Bool
		{
			if (otherVars.length == 0) return false;
			var dot = fileNameLow.lastIndexOf('.');
			var stem = dot > 0 ? fileNameLow.substr(0, dot) : fileNameLow;
			for (ov in otherVars)
			{
				if (stem == ov || stem.endsWith('-' + ov)) return true;
			}
			return false;
		}

		// Include active song JSON/script/audio/video files & seed metadata stage/chars
		var pendingVideos:Array<String> = [];
		var wantedVocals:Map<String, Bool> = new Map();
		var albumName = '';
		for (rel in matchedSongFiles)
		{
			var sub = stripKnownPrefix(rel.toLowerCase());
			var rest = sub.substr(15);
			var sl = rest.indexOf('/');
			var inner = rest.substr(sl + 1);
			var baseName = inner.indexOf('/') >= 0 ? inner.substr(inner.lastIndexOf('/') + 1) : inner;
			if (inner.startsWith('videos/'))
			{
				if (!isOtherVarFile(baseName)) pendingVideos.push(rel);
				continue;
			}
			if (baseName.endsWith('.json') || baseName.endsWith('.hxc') || baseName.endsWith('.hx'))
			{
				if (isOtherVarFile(baseName)) continue;
				addRel(rel, true);
				if (baseName.endsWith('.json') && baseName.indexOf('metadata') >= 0)
				{
					try
					{
						var meta = parseLooseJson(File.getContent(rootDir + '/' + rel));
						var pd:Dynamic = (meta != null && meta.playData != null) ? meta.playData : null;
						if (pd != null)
						{
							if (pd.stage != null) queueStage(Std.string(pd.stage));
							if (pd.album != null) albumName = Std.string(pd.album).trim().toLowerCase();
							if (pd.characters != null)
							{
								if (pd.characters.player != null) queueChar(Std.string(pd.characters.player));
								if (pd.characters.opponent != null) queueChar(Std.string(pd.characters.opponent));
								if (pd.characters.girlfriend != null) queueChar(Std.string(pd.characters.girlfriend));
								for (vf in [pd.characters.playerVocals, pd.characters.opponentVocals])
								{
									if (vf != null && Std.isOfType(vf, Array))
										for (vt in (cast vf : Array<Dynamic>))
											if (vt != null) wantedVocals.set(Std.string(vt).trim().toLowerCase(), true);
								}
							}
						}
					}
					catch (_:Dynamic) {}
				}
			}
			else if (baseName.endsWith('.ogg'))
			{
				if (isOtherVarFile(baseName)) continue;
				if (activeVar.length == 0 && baseName.startsWith('voices-') && wantedVocals.keys().hasNext())
				{
					var vBody = baseName.substr(7, baseName.length - 11);
					if (!wantedVocals.exists(vBody))
					{
						var isOther = false;
						for (ov in otherVars) if (vBody.endsWith('-' + ov)) { isOther = true; break; }
						if (isOther) continue;
					}
				}
				addRel(rel, false);
			}
			else
			{
				if (!isOtherVarFile(baseName)) addRel(rel, false);
			}
		}

		// Include matching story level JSON(s) & album icon
		for (rel in allFiles)
		{
			var sub = stripKnownPrefix(rel.toLowerCase());
			if (sub.startsWith('ui/story-mode/levels/') && sub.endsWith('.json'))
			{
				try
				{
					var lvlTxt = File.getContent(rootDir + '/' + rel).toLowerCase();
					for (slug in matchedSlugs.keys())
						if (lvlTxt.indexOf('"' + slug + '"') >= 0) { addRel(rel, false); break; }
				}
				catch (_:Dynamic) {}
			}
			else if (albumName.length > 0 && sub.startsWith('ui/freeplay/albums/' + albumName + '.'))
				addRel(rel, false);
		}

		var quoteRe = ~/"([^"\r\n]{2,140})"|'([^'\r\n]{2,140})'/g;
		var vidRefs:Map<String, Bool> = new Map();
		var scanIdx = 0;
		var charIdx = 0;
		var stageIdx = 0;
		while (charIdx < charsQueue.length || stageIdx < stagesQueue.length || scanIdx < scanQueue.length)
		{
			while (stageIdx < stagesQueue.length)
			{
				var stName = stagesQueue[stageIdx++];
				if (stageDirNames.exists(stName)) addDir(stageDirNames.get(stName), true);
				if (stageRootFiles.exists(stName)) for (r in stageRootFiles.get(stName)) addRel(r, true);
			}
			while (charIdx < charsQueue.length)
			{
				var chName = charsQueue[charIdx++];
				if (charDirNames.exists(chName)) addDir(charDirNames.get(chName), true);
				if (charRootFiles.exists(chName)) for (r in charRootFiles.get(chName)) addRel(r, true);
				for (rel in allFiles)
				{
					var sub = stripKnownPrefix(rel.toLowerCase());
					if (sub.startsWith('ui/freeplay/characters/' + chName + '.'))
						addRel(rel, false);
				}
			}
			while (scanIdx < scanQueue.length)
			{
				var sRel = scanQueue[scanIdx++];
				try
				{
					var abs = rootDir + '/' + sRel;
					if (!FileSystem.exists(abs) || FileSystem.stat(abs).size > 2 * 1024 * 1024) continue;
					var txt = File.getContent(abs);
					var pos = 0;
					while (quoteRe.matchSub(txt, pos))
					{
						var mp = quoteRe.matchedPos();
						pos = mp.pos + mp.len;
						var raw = quoteRe.matched(1) != null ? quoteRe.matched(1) : quoteRe.matched(2);
						if (raw == null) continue;
						var clean = backend.VSliceModCompat.stripLibraryPrefix(raw).trim().replace('\\', '/');
						while (clean.startsWith('/')) clean = clean.substr(1);
						var cl = clean.toLowerCase();
						if (cl.length < 2) continue;
						var isMetaJson = sRel.toLowerCase().indexOf('metadata') >= 0 && sRel.toLowerCase().endsWith('.json');
						if (!isMetaJson && charDirNames.exists(cl)) queueChar(cl);
						if (!isMetaJson && stageDirNames.exists(cl)) queueStage(cl);
						if (cl.startsWith('characters/'))
						{
							var cStem = cl.substr(11);
							var dotC = cStem.lastIndexOf('.');
							if (dotC > 0) cStem = cStem.substr(0, dotC);
							if (charRootFiles.exists(cStem)) for (r in charRootFiles.get(cStem)) addRel(r, true);
							if (charDirNames.exists(cStem)) queueChar(cStem);
						}
						if (cl.indexOf('videos/') >= 0)
						{
							var vBase = cl.substr(cl.lastIndexOf('/') + 1);
							var vDot = vBase.lastIndexOf('.');
							if (vDot > 0) vBase = vBase.substr(0, vDot);
							if (vBase.length > 0) vidRefs.set(vBase, true);
						}
						for (ext in ['', '.png', '.xml', '.txt', '.json', '.ogg', '.mp4', '.webm', '.hxc', '.hx'])
						{
							for (sp in subPrefixes)
								addRel(sp + cl + ext, ext == '.json' || ext == '.hxc' || ext == '.hx');
						}
					}
				}
				catch (_:Dynamic) {}
			}
		}

		for (vRel in pendingVideos)
		{
			var vl = vRel.toLowerCase();
			var vBase = vl.substr(vl.lastIndexOf('/') + 1);
			var vDot = vBase.lastIndexOf('.');
			if (vDot > 0) vBase = vBase.substr(0, vDot);
			if (!vidRefs.keys().hasNext() || vidRefs.exists(vBase))
				addRel(vRel, false);
		}

		var out:Array<String> = [];
		for (k in selected.keys()) out.push(k);
		out.sort(function(a, b) return a < b ? -1 : (a > b ? 1 : 0));
		return out;
	}

	static function collectVSliceLiteRelPaths(rootDir:String, allFiles:Array<String>, songName:String, diff:String, ?voiceTrack:String = ''):Array<String>
	{
		var hasModularSongs = false;
		var hasLegacySongs = false;
		for (rel in allFiles)
		{
			var l = rel.toLowerCase();
			if (l.startsWith('shared/')) l = l.substr(7);
			else if (l.startsWith('preload/')) l = l.substr(8);
			else if (l.startsWith('_merge/')) l = l.substr(7);
			if (l.startsWith('gameplay/songs/')) hasModularSongs = true;
			else if (l.startsWith('data/songs/')) hasLegacySongs = true;
		}
		if (hasModularSongs && !hasLegacySongs)
			return collectVSliceModularLiteRelPaths(rootDir, allFiles, songName, diff, voiceTrack);

		var lowerMap:Map<String, String> = new Map();
		var dirPrefixes:Map<String, Array<String>> = new Map();
		var subPrefixes:Array<String> = ['', 'shared/', 'preload/'];

		for (rel in allFiles)
		{
			var low = rel.toLowerCase();
			lowerMap.set(low, rel);
			var slash = low.lastIndexOf('/');
			while (slash > 0)
			{
				var dir = low.substr(0, slash);
				var bucket = dirPrefixes.get(dir);
				if (bucket == null)
				{
					bucket = [];
					dirPrefixes.set(dir, bucket);
				}
				bucket.push(rel);
				slash = dir.lastIndexOf('/');
			}
		}

		var selected:Map<String, Bool> = new Map();
		var scriptsToScan:Array<String> = [];
		var scriptsSeen:Map<String, Bool> = new Map();
		var charsQueue:Array<String> = [];
		var charsSeen:Map<String, Bool> = new Map();
		var stagesQueue:Array<String> = [];
		var stagesSeen:Map<String, Bool> = new Map();

		function addRel(rel:String, scanIfScript:Bool = true)
		{
			if (rel == null || rel.length == 0) return;
			var canonical = lowerMap.get(rel.toLowerCase());
			if (canonical != null)
			{
				selected.set(canonical, true);
				var cl = canonical.toLowerCase();
				if (scanIfScript && (cl.endsWith('.hxc') || cl.endsWith('.hx') || cl.endsWith('.lua')) && !scriptsSeen.exists(canonical))
				{
					scriptsSeen.set(canonical, true);
					scriptsToScan.push(canonical);
				}
			}
		}

		function addAcrossSubs(subRel:String, scanIfScript:Bool = true)
		{
			if (subRel == null || subRel.length == 0) return;
			var clean = backend.VSliceModCompat.stripLibraryPrefix(subRel).replace('\\', '/');
			while (clean.startsWith('/')) clean = clean.substr(1);
			if (clean.length == 0) return;
			for (sp in subPrefixes)
				addRel(sp + clean, scanIfScript);
		}

		function addDirAcrossSubs(subDir:String, scanIfScript:Bool = true)
		{
			var clean = subDir.replace('\\', '/').toLowerCase();
			while (clean.startsWith('/')) clean = clean.substr(1);
			while (clean.endsWith('/')) clean = clean.substr(0, clean.length - 1);
			for (sp in subPrefixes)
			{
				var bucket = dirPrefixes.get((sp + clean).toLowerCase());
				if (bucket != null)
					for (r in bucket) addRel(r, scanIfScript);
			}
		}

		function addImageAcrossSubs(raw:String)
		{
			if (raw == null) return;
			var s = backend.VSliceModCompat.stripLibraryPrefix(raw).trim().replace('\\', '/');
			while (s.startsWith('/')) s = s.substr(1);
			if (s.toLowerCase().startsWith('images/')) s = s.substr(7);
			var low = s.toLowerCase();
			if (low.endsWith('.png') || low.endsWith('.xml') || low.endsWith('.txt')) s = s.substr(0, s.length - 4);
			while (s.endsWith('/')) s = s.substr(0, s.length - 1);
			if (s.length == 0 || s.startsWith('#')) return;

			addAcrossSubs('images/$s.png');
			addAcrossSubs('images/$s.xml');
			addAcrossSubs('images/$s.txt');
			addAcrossSubs('images/$s.json');
			for (sp in subPrefixes)
			{
				if (lowerMap.exists((sp + 'images/' + s + '/animation.json').toLowerCase()))
					addDirAcrossSubs('images/$s');
			}
		}

		function addChar(name:String)
		{
			if (name == null) return;
			var c = name.trim();
			if (c.length == 0 || c == 'null' || charsSeen.exists(c.toLowerCase())) return;
			charsSeen.set(c.toLowerCase(), true);
			charsQueue.push(c);
		}

		function addMediaAcrossSubs(raw:String)
		{
			if (raw == null) return;
			var rawClean = backend.VSliceModCompat.stripLibraryPrefix(raw).trim().replace('\\', '/');
			while (rawClean.startsWith('/')) rawClean = rawClean.substr(1);
			if (rawClean.length == 0) return;
			var hadTrailingSlash = rawClean.endsWith('/');
			var s = rawClean;
			while (s.endsWith('/')) s = s.substr(0, s.length - 1);
			if (s.length == 0) return;
			var sl = s.toLowerCase();

			// dynamic directory prefixes used in scripts, e.g. Paths.image('ui/popup/frasco/' + ...), 'efectos/' + ...
			if (hadTrailingSlash && sl.length >= 2)
			{
				var genericDirs = ['images', 'sounds', 'music', 'videos', 'data', 'scripts', 'characters', 'songs', 'stages', 'shared', 'preload', 'fonts', 'shaders', 'weeks'];
				if (!genericDirs.contains(sl) && !sl.startsWith('data/') && !sl.startsWith('songs/') && !sl.startsWith('scripts/')
					&& !sl.startsWith('images/characters') && !sl.startsWith('characters/'))
				{
					var isImgSub = sl.startsWith('images/');
					var isSndSub = sl.startsWith('sounds/') || sl.startsWith('music/') || sl.startsWith('videos/');
					if (isImgSub || isSndSub)
					{
						addDirAcrossSubs(s, false);
					}
					else
					{
						addDirAcrossSubs('images/$s', false);
						addDirAcrossSubs('sounds/$s', false);
						addDirAcrossSubs('music/$s', false);
						addDirAcrossSubs('videos/$s', false);
					}
				}
				return;
			}

			addAcrossSubs(s);
			addImageAcrossSubs(s);

			var baseNoExt = s;
			if (sl.endsWith('.ogg') || sl.endsWith('.wav') || sl.endsWith('.mp4') || sl.endsWith('.mkv') || sl.endsWith('.mov'))
				baseNoExt = s.substr(0, s.length - 4);
			else if (sl.endsWith('.webm') || sl.endsWith('.frag') || sl.endsWith('.vert'))
				baseNoExt = s.substr(0, s.length - 5);

			addAcrossSubs('sounds/$baseNoExt.ogg');
			addAcrossSubs('sounds/$baseNoExt.wav');
			addAcrossSubs('music/$baseNoExt.ogg');
			addAcrossSubs('videos/$baseNoExt.mp4');
			addAcrossSubs('videos/$baseNoExt.webm');
			addAcrossSubs('videos/$baseNoExt.mkv');
			addAcrossSubs('videos/$baseNoExt.mov');
			// V-Slice polymod double-videos folder layout (e.g. videos/videos/GTV.mp4)
			addAcrossSubs('videos/videos/$baseNoExt.mp4');
			addAcrossSubs('videos/videos/$baseNoExt.webm');
			addAcrossSubs('videos/videos/$baseNoExt.mkv');
			addAcrossSubs('videos/videos/$baseNoExt.mov');
			addAcrossSubs('images/$baseNoExt.mp4');
			addAcrossSubs('images/$baseNoExt.webm');
			addAcrossSubs('$baseNoExt.mp4');
			addAcrossSubs('shaders/$baseNoExt.frag');
			addAcrossSubs('shaders/$baseNoExt.vert');
			addAcrossSubs('fonts/$s');

			// dynamic filename prefixes, e.g. 'bendy/Damage0' + i, 'bendy/flash' + i, 'cup/attacks/chaser' + i
			var lastSlash = baseNoExt.lastIndexOf('/');
			if (lastSlash > 0 && lastSlash < baseNoExt.length - 1)
			{
				var dirPart = baseNoExt.substr(0, lastSlash);
				var stemLow = baseNoExt.substr(lastSlash + 1).toLowerCase();
				var dirLow = dirPart.toLowerCase();
				if (stemLow.length >= 4 && !dirLow.startsWith('characters') && !dirLow.startsWith('data') && !dirLow.startsWith('songs'))
				{
					var matchedDirect = false;
					for (sp in subPrefixes)
					{
						if (lowerMap.exists((sp + 'images/' + baseNoExt + '.png').toLowerCase())
							|| lowerMap.exists((sp + 'sounds/' + baseNoExt + '.ogg').toLowerCase())
							|| lowerMap.exists((sp + 'music/' + baseNoExt + '.ogg').toLowerCase()))
						{
							matchedDirect = true;
							break;
						}
					}
					if (!matchedDirect)
					{
						for (kind in ['images', 'sounds', 'music'])
						{
							for (sp in subPrefixes)
							{
								var bucket = dirPrefixes.get((sp + kind + '/' + dirPart).toLowerCase());
								if (bucket == null) continue;
								for (cand in bucket)
								{
									var cBase = cand.substr(cand.lastIndexOf('/') + 1).toLowerCase();
									if (!cBase.startsWith(stemLow)) continue;
									if (cBase.endsWith('.png') || cBase.endsWith('.xml') || cBase.endsWith('.txt')
										|| cBase.endsWith('.ogg') || cBase.endsWith('.wav'))
										addRel(cand, false);
								}
							}
						}
					}
				}
			}

			if (!baseNoExt.contains('/') && baseNoExt.length >= 2 && baseNoExt.length <= 64)
			{
				addImageAcrossSubs('icons/$baseNoExt');
				addImageAcrossSubs('icons/icon-$baseNoExt');
				for (sp in subPrefixes)
				{
					if (lowerMap.exists((sp + 'data/characters/$baseNoExt.json').toLowerCase())
						|| lowerMap.exists((sp + 'characters/$baseNoExt.json').toLowerCase()))
					{
						addChar(baseNoExt);
						break;
					}
				}
				// Check noteStyles separately so a character with the same id cannot skip it.
				for (sp in subPrefixes)
				{
					var dynNsRel = lowerMap.get((sp + 'data/notestyles/$baseNoExt.json').toLowerCase());
					if (dynNsRel != null && !selected.exists(dynNsRel))
					{
						addRel(dynNsRel, false);
						try
						{
							var dynNsTxt = File.getContent(rootDir + '/' + dynNsRel);
							for (tok in extractQuotedStrings(dynNsTxt))
								addImageAcrossSubs(tok);
						}
						catch (_:Dynamic) {}
					}
				}
			}
		}

		function addStage(name:String)
		{
			if (name == null) return;
			var c = name.trim();
			if (c.length == 0 || stagesSeen.exists(c.toLowerCase())) return;
			stagesSeen.set(c.toLowerCase(), true);
			stagesQueue.push(c);
			var mapped = backend.VSliceModCompat.mapVSliceStage(c);
			if (mapped != null && mapped.length > 0 && !stagesSeen.exists(mapped.toLowerCase()))
			{
				stagesSeen.set(mapped.toLowerCase(), true);
				stagesQueue.push(mapped);
			}
		}

		// minimal mod metadata, shaders, and essential gameplay helpers only
		addRel('_polymod_meta.json');
		addRel('_polymod_icon.png');
		addRel('pack.json');
		addRel('pack.png');
		addDirAcrossSubs('shaders', false);

		// include compact countdown sounds only
		for (rel in allFiles)
		{
			var low = rel.toLowerCase();
			var sub = low.startsWith('shared/') ? low.substr(7) : (low.startsWith('preload/') ? low.substr(8) : low);
			if (sub.startsWith('sounds/gameplay/countdown/') && sub.endsWith('.ogg'))
				addRel(rel, false);
			else if (sub.startsWith('sounds/intro') && sub.endsWith('.ogg'))
				addRel(rel, false);
		}

		inline function alnumOnly(str:String):String
		{
			if (str == null) return '';
			var sb = new StringBuf();
			var l = str.toLowerCase();
			for (i in 0...l.length)
			{
				var c = l.charCodeAt(i);
				if ((c >= 97 && c <= 122) || (c >= 48 && c <= 57))
					sb.addChar(c);
			}
			return sb.toString();
		}

		var normSlug = songName != null ? backend.Paths.formatToSongPath(songName) : '';
		var rawLower = songName != null ? songName.trim().toLowerCase() : '';
		var alnumSlug = alnumOnly(songName);
		var matchedSlugs:Map<String, Bool> = new Map();
		if (normSlug.length > 0) matchedSlugs.set(normSlug, true);
		if (rawLower.length > 0) matchedSlugs.set(rawLower, true);

		// determine active V-Slice song variation from selected difficulty OR room voiceTrack
		var normDiffLow:String = (diff != null) ? diff.trim().toLowerCase() : '';
		var normVtLow:String = (voiceTrack != null) ? voiceTrack.trim().toLowerCase() : '';
		var activeVar = '';
		if (normDiffLow == 'erect' || normDiffLow == 'nightmare')
			activeVar = 'erect';
		else if (normVtLow.length > 0)
			activeVar = normVtLow;
		else if (normDiffLow.length > 0 && normDiffLow != 'easy' && normDiffLow != 'normal' && normDiffLow != 'hard')
			activeVar = normDiffLow;

		// discover actual V-Slice song folder slug from data/songs/<dir>/<dir>-metadata*.json (songName)
		for (rel in allFiles)
		{
			var low = rel.toLowerCase();
			var sub = low;
			if (sub.startsWith('shared/')) sub = sub.substr(7);
			else if (sub.startsWith('preload/')) sub = sub.substr(8);
			if (!sub.startsWith('data/songs/') || !sub.endsWith('.json') || sub.indexOf('metadata') < 0) continue;
			var rest = sub.substr(11);
			var sl = rest.indexOf('/');
			if (sl <= 0) continue;
			var folder = rest.substr(0, sl);
			if (folder == rawLower || backend.Paths.formatToSongPath(folder) == normSlug || (alnumSlug.length > 0 && alnumOnly(folder) == alnumSlug))
			{
				matchedSlugs.set(folder, true);
				continue;
			}
			try
			{
				var metaObj = parseLooseJson(File.getContent(rootDir + '/' + rel));
				if (metaObj != null && metaObj.songName != null)
				{
					var dn = Std.string(metaObj.songName).trim();
					if (dn.toLowerCase() == rawLower || backend.Paths.formatToSongPath(dn) == normSlug || (alnumSlug.length > 0 && alnumOnly(dn) == alnumSlug))
						matchedSlugs.set(folder, true);
				}
			}
			catch (_:Dynamic) {}
		}

		// verify custom activeVar actually has a matching metadata file
		if (activeVar.length > 0 && activeVar != 'erect')
		{
			var hasVarMeta = false;
			for (slug in matchedSlugs.keys())
			{
				for (sp in subPrefixes)
				{
					if (lowerMap.exists((sp + 'data/songs/$slug/$slug-metadata-$activeVar.json').toLowerCase()))
					{
						hasVarMeta = true;
						break;
					}
				}
			}
			if (!hasVarMeta) activeVar = '';
		}

		// include only the level JSON that lists this song (skip unrelated week/level metadata)
		for (rel in allFiles)
		{
			var low = rel.toLowerCase();
			var sub = low.startsWith('shared/') ? low.substr(7) : (low.startsWith('preload/') ? low.substr(8) : low);
			if (!sub.startsWith('data/levels/') || !sub.endsWith('.json')) continue;
			try
			{
				var lvlTxt = File.getContent(rootDir + '/' + rel).toLowerCase();
				for (slug in matchedSlugs.keys())
				{
					if (lvlTxt.indexOf('"' + slug + '"') >= 0)
					{
						addRel(rel, false);
						break;
					}
				}
			}
			catch (_:Dynamic) {}
		}

		// include only the active variation's data/songs/<slug>/* files first so we know exact audio & characters
		var songJsonRels:Array<String> = [];
		var songAudioCandidates:Array<String> = [];
		var knownOtherVars:Array<String> = [];
		for (rel in allFiles)
		{
			var low = rel.toLowerCase();
			var sub = low;
			if (sub.startsWith('shared/')) sub = sub.substr(7);
			else if (sub.startsWith('preload/')) sub = sub.substr(8);

			if (sub.startsWith('data/songs/'))
			{
				var rest = sub.substr(11);
				var sl = rest.indexOf('/');
				if (sl > 0)
				{
					var folder = rest.substr(0, sl);
					var fileName = rest.substr(sl + 1);
					if (matchedSlugs.exists(folder) || matchedSlugs.exists(backend.Paths.formatToSongPath(folder)))
					{
						var keepSongData = true;
						if (fileName.endsWith('.json'))
						{
							var varMetaRe = ~/-metadata-([a-z0-9_]+)\.json$/i;
							var varChartRe = ~/-chart-([a-z0-9_]+)\.json$/i;
							if (varMetaRe.match(fileName))
							{
								var v = varMetaRe.matched(1).toLowerCase();
								if (v != activeVar) { keepSongData = false; if (!knownOtherVars.contains(v)) knownOtherVars.push(v); }
							}
							else if (varChartRe.match(fileName))
							{
								var v = varChartRe.matched(1).toLowerCase();
								if (v != activeVar) { keepSongData = false; if (!knownOtherVars.contains(v)) knownOtherVars.push(v); }
							}
							else if (activeVar.length > 0 && (fileName.endsWith('-metadata.json') || fileName.endsWith('-chart.json')))
							{
								// keep base metadata only if variation metadata doesn't exist
								var varFile = fileName.substr(0, fileName.length - 5) + '-' + activeVar + '.json';
								var varExists = false;
								for (sp in subPrefixes)
									if (lowerMap.exists((sp + 'data/songs/$folder/$varFile').toLowerCase())) { varExists = true; break; }
								if (varExists) keepSongData = false;
							}
						}
						if (keepSongData)
						{
							addRel(rel);
							if (sub.endsWith('.json')) songJsonRels.push(rel);
						}
					}
				}
			}
			else if (sub.startsWith('songs/'))
			{
				var rest = sub.substr(6);
				var sl = rest.indexOf('/');
				if (sl > 0)
				{
					var folder = rest.substr(0, sl);
					if (matchedSlugs.exists(folder) || matchedSlugs.exists(backend.Paths.formatToSongPath(folder)))
						songAudioCandidates.push(rel);
				}
			}
		}

		var noteStyles:Array<String> = [];
		var wantedInstSuffix:String = activeVar;
		var wantedVocalTokens:Array<String> = [];
		var activeEvents:Map<String, Bool> = new Map();
		var activeNoteKinds:Map<String, Bool> = new Map();
		for (jRel in songJsonRels)
		{
			try
			{
				var obj = parseLooseJson(File.getContent(rootDir + '/' + jRel));
				if (obj == null) continue;
				if (obj.playData != null)
				{
					var pd:Dynamic = obj.playData;
					if (pd.stage != null) addStage(Std.string(pd.stage));
					if (pd.noteStyle != null)
					{
						var ns = Std.string(pd.noteStyle).trim();
						if (ns.length > 0 && !noteStyles.contains(ns)) noteStyles.push(ns);
					}
					if (Std.isOfType(pd.songVariations, Array))
					{
						for (sv in (cast pd.songVariations : Array<Dynamic>))
						{
							var svs = Std.string(sv).trim().toLowerCase();
							if (svs.length > 0 && svs != activeVar && !knownOtherVars.contains(svs))
								knownOtherVars.push(svs);
						}
					}
					if (pd.characters != null)
					{
						var ch:Dynamic = pd.characters;
						if (ch.player != null) { var s = Std.string(ch.player); addChar(s); wantedVocalTokens.push(s.toLowerCase()); }
						if (ch.opponent != null) { var s = Std.string(ch.opponent); addChar(s); wantedVocalTokens.push(s.toLowerCase()); }
						if (ch.girlfriend != null) addChar(Std.string(ch.girlfriend));
						if (ch.instrumental != null && Std.string(ch.instrumental).trim().length > 0)
							wantedInstSuffix = Std.string(ch.instrumental).trim().toLowerCase();
						if (Std.isOfType(ch.opponentVocals, Array))
							for (ov in (cast ch.opponentVocals : Array<Dynamic>)) wantedVocalTokens.push(Std.string(ov).trim().toLowerCase());
						if (Std.isOfType(ch.playerVocals, Array))
							for (pv in (cast ch.playerVocals : Array<Dynamic>)) wantedVocalTokens.push(Std.string(pv).trim().toLowerCase());
					}
				}
				if (Std.isOfType(obj.events, Array))
				{
					for (ev in (cast obj.events : Array<Dynamic>))
					{
						if (ev == null || ev.e == null) continue;
						var evName = Std.string(ev.e).trim().toLowerCase();
						activeEvents.set(evName, true);
						var v:Dynamic = ev.v;
						if (v != null)
						{
							if (evName == 'changecharacter' || evName == 'setcharacter' || evName == 'change character')
							{
								if (Reflect.hasField(v, 'value2') && v.value2 != null) addChar(Std.string(v.value2));
								if (Reflect.hasField(v, 'char') && v.char != null) addChar(Std.string(v.char));
								if (Reflect.hasField(v, 'character') && v.character != null) addChar(Std.string(v.character));
							}
							if (evName == 'sethealthicon' || evName == 'set health icon')
							{
								if (Reflect.hasField(v, 'id') && v.id != null)
								{
									var icTok = Std.string(v.id).trim();
									if (icTok.length > 0)
									{
										addImageAcrossSubs('icons/icon-$icTok');
										addImageAcrossSubs('icons/$icTok');
									}
								}
							}
							// event-name-agnostic: if ANY event field value matches an existing mod character JSON, icon PNG, or video file, pull it
							if (Type.typeof(v) == TObject)
							{
								for (fk in Reflect.fields(v))
								{
									var fv = Reflect.field(v, fk);
									if (fv == null || !Std.isOfType(fv, String)) continue;
									for (part in Std.string(fv).split(','))
									{
										var tok = part.trim();
										if (tok.length == 0) continue;
										var tokLow = tok.toLowerCase();
										if (lowerMap.exists('data/characters/$tokLow.json') || lowerMap.exists('characters/$tokLow.json'))
											addChar(tok);
										for (sp in subPrefixes)
										{
											if (lowerMap.exists((sp + 'images/icons/icon-$tokLow.png').toLowerCase())
												|| lowerMap.exists((sp + 'images/icons/$tokLow.png').toLowerCase()))
											{
												addImageAcrossSubs('icons/icon-$tokLow');
												addImageAcrossSubs('icons/$tokLow');
												break;
											}
										}
										// event-name-agnostic: if ANY event field value matches a mod video file, pull it
										var tokBase = tokLow;
										if (tokBase.endsWith('.mp4') || tokBase.endsWith('.mkv') || tokBase.endsWith('.mov'))
											tokBase = tokBase.substr(0, tokBase.length - 4);
										else if (tokBase.endsWith('.webm'))
											tokBase = tokBase.substr(0, tokBase.length - 5);
										if (tokBase.startsWith('videos/'))
											tokBase = tokBase.substr(7);
										if (tokBase.startsWith('videos/'))
											tokBase = tokBase.substr(7);
										if (tokBase.length > 0)
										{
											for (vExt in ['.mp4', '.webm', '.mkv', '.mov'])
											{
												addAcrossSubs('videos/$tokBase$vExt', false);
												addAcrossSubs('videos/videos/$tokBase$vExt', false);
											}
										}
									}
								}
							}
						}
					}
				}
				if (obj.notes != null)
				{
					for (dk in Reflect.fields(obj.notes))
					{
						var arr:Dynamic = Reflect.field(obj.notes, dk);
						if (Std.isOfType(arr, Array))
						{
							for (nt in (cast arr : Array<Dynamic>))
							{
								if (nt != null && nt.k != null)
								{
									var kLow = Std.string(nt.k).trim().toLowerCase();
									if (kLow.length > 0) activeNoteKinds.set(kLow, true);
								}
							}
						}
					}
				}
			}
			catch (_:Dynamic) {}
		}

		var audioOggBases:Map<String, Bool> = new Map();
		for (aRel in songAudioCandidates)
		{
			var al = aRel.toLowerCase();
			if (al.endsWith('.ogg'))
				audioOggBases.set(al.substr(0, al.length - 4), true);
		}
		for (aRel in songAudioCandidates)
		{
			var al = aRel.toLowerCase();
			var slash = al.lastIndexOf('/');
			var fn = (slash >= 0) ? al.substr(slash + 1) : al;
			var dot = fn.lastIndexOf('.');
			var ext = (dot > 0) ? fn.substr(dot) : '';
			var base = (dot > 0) ? fn.substr(0, dot) : fn;
			if (ext != '.ogg' && audioOggBases.exists(al.substr(0, al.length - ext.length))) continue;
			if (base.indexOf('_old') >= 0 || base.endsWith('-old')) continue;

			// Never let a song variation name that matches an active vocal token
			// (e.g. songVariations includes "vamp" while opponentVocals is ["vamp"]) strip the vocal track.
			var isExactWantedVoice = false;
			if (base.startsWith('voices-'))
			{
				var vBody = base.substr(7);
				for (wt in wantedVocalTokens)
				{
					if (wt == null || wt.length == 0) continue;
					var wtBase = wt.indexOf('-') > 0 ? wt.substr(0, wt.indexOf('-')) : wt;
					if (activeVar.length > 0 && (vBody == (wt + '-' + activeVar) || vBody == (wtBase + '-' + activeVar)))
					{
						isExactWantedVoice = true;
						break;
					}
					if (wantedInstSuffix.length > 0 && (vBody == (wt + '-' + wantedInstSuffix) || vBody == (wtBase + '-' + wantedInstSuffix)))
					{
						isExactWantedVoice = true;
						break;
					}
					if (vBody == wt || vBody == wtBase)
					{
						if (activeVar.length == 0)
						{
							isExactWantedVoice = true;
							break;
						}
						var hasVarVoice = false;
						for (c2 in songAudioCandidates)
						{
							var l2 = c2.toLowerCase();
							if (l2.endsWith('/voices-' + wt + '-' + activeVar + '.ogg') || l2.endsWith('/voices-' + wtBase + '-' + activeVar + '.ogg'))
							{
								hasVarVoice = true;
								break;
							}
						}
						if (!hasVarVoice)
						{
							isExactWantedVoice = true;
							break;
						}
					}
				}
			}

			var belongsOtherVar = false;
			if (!isExactWantedVoice)
			{
				for (ov in knownOtherVars)
				{
					if (ov.length > 0 && (base.endsWith('-' + ov) || base.indexOf('-' + ov + '-') >= 0))
					{
						belongsOtherVar = true;
						break;
					}
				}
			}
			if (belongsOtherVar) continue;
			if (activeVar.length > 0)
			{
				// for variation (e.g. erect): prefer -<var> files, fall back to bare Inst/Voices if no -<var> exists
				if (base == 'inst' && wantedInstSuffix.length > 0)
				{
					var hasVarInst = false;
					for (c2 in songAudioCandidates)
					{
						var l2 = c2.toLowerCase();
						if (l2.endsWith('/inst-' + wantedInstSuffix + '.ogg')) { hasVarInst = true; break; }
					}
					if (hasVarInst) continue;
				}
			}
			addRel(aRel, false);
		}

		// include only active song script + chart-used event/notekind scripts
		for (slug in matchedSlugs.keys())
		{
			if (activeVar.length > 0)
			{
				addAcrossSubs('scripts/songs/$slug-$activeVar.hxc', true);
				addAcrossSubs('scripts/songs/$slug-$activeVar.hx', true);
				addDirAcrossSubs('scripts/songs/$slug-$activeVar', true);
			}
			addAcrossSubs('scripts/songs/$slug.hxc', true);
			addAcrossSubs('scripts/songs/$slug.hx', true);
			addDirAcrossSubs('scripts/songs/$slug', true);
		}
		var anySongSuperRe = ~/\bsuper\s*\(\s*['"]([^'"]+)['"](?:\s*,\s*\{[\s\S]*?\bvariation\s*:\s*['"]([^'"]+)['"])?/m;
		for (rel in allFiles)
		{
			var low = rel.toLowerCase();
			var sub = low.startsWith('shared/') ? low.substr(7) : (low.startsWith('preload/') ? low.substr(8) : low);
			if (!sub.startsWith('scripts/songs/') || (!sub.endsWith('.hxc') && !sub.endsWith('.hx'))) continue;
			try
			{
				var src = File.getContent(rootDir + '/' + rel);
				if (src == null || !anySongSuperRe.match(src)) continue;
				var sid = anySongSuperRe.matched(1).trim().toLowerCase();
				var svar = anySongSuperRe.matched(2);
				var svarLow = (svar != null) ? svar.trim().toLowerCase() : '';
				if ((matchedSlugs.exists(sid) || matchedSlugs.exists(backend.Paths.formatToSongPath(sid)))
					&& (svarLow.length == 0 || svarLow == activeVar))
					addRel(rel, true);
			}
			catch (_:Dynamic) {}
		}
		for (evKey in activeEvents.keys())
		{
			addAcrossSubs('scripts/events/$evKey.hxc', true);
			addAcrossSubs('scripts/events/$evKey.hx', true);
			addAcrossSubs('scripts/events/${evKey}event.hxc', true);
			addAcrossSubs('scripts/events/${evKey}event.hx', true);
			addAcrossSubs('scripts/events/${evKey}songevent.hxc', true);
			addAcrossSubs('scripts/events/${evKey}songevent.hx', true);
		}
		for (nkKey in activeNoteKinds.keys())
		{
			addAcrossSubs('scripts/notekinds/$nkKey.hxc', true);
			addAcrossSubs('scripts/notekinds/$nkKey.hx', true);
			addAcrossSubs('scripts/notekinds/${nkKey}notekind.hxc', true);
			addAcrossSubs('scripts/notekinds/${nkKey}notekind.hx', true);
			addAcrossSubs('scripts/notes/$nkKey.hxc', true);
			addAcrossSubs('scripts/notes/$nkKey.hx', true);
		}
		// V-Slice allows SongEvent / NoteKind scripts to have arbitrary filenames that register their ID via super('id')
		var superIdRe = ~/\bsuper\s*\(\s*['"]([^'"]+)['"]/;
		for (rel in allFiles)
		{
			var low = rel.toLowerCase();
			var sub = low.startsWith('shared/') ? low.substr(7) : (low.startsWith('preload/') ? low.substr(8) : low);
			if (!sub.endsWith('.hxc') && !sub.endsWith('.hx')) continue;
			var isEvDir:Bool = sub.startsWith('scripts/events/');
			var isNkDir:Bool = sub.startsWith('scripts/notekinds/') || sub.startsWith('scripts/notes/');
			if (!isEvDir && !isNkDir) continue;
			try
			{
				var src = File.getContent(rootDir + '/' + rel);
				if (src == null || !superIdRe.match(src)) continue;
				var regId = superIdRe.matched(1).trim().toLowerCase();
				if (regId.length == 0) continue;
				if ((isEvDir && activeEvents.exists(regId)) || (isNkDir && activeNoteKinds.exists(regId)))
					addRel(rel, true);
			}
			catch (_:Dynamic) {}
		}
		// include compact gameplay helper modules from scripts/modules & source
		// or when this V-Slice mod only contains a single song, without scraping unrelated weeks
		var allModSongSlugs:Map<String, Bool> = new Map();
		for (rel in allFiles)
		{
			var low = rel.toLowerCase();
			var sub = low.startsWith('shared/') ? low.substr(7) : (low.startsWith('preload/') ? low.substr(8) : low);
			if (!sub.startsWith('data/songs/')) continue;
			var rest = sub.substr(11);
			var sl = rest.indexOf('/');
			if (sl > 0) allModSongSlugs.set(rest.substr(0, sl), true);
		}
		var modSongSlugCount = 0;
		for (_ in allModSongSlugs.keys()) modSongSlugCount++;

		for (rel in allFiles)
		{
			var low = rel.toLowerCase();
			var sub = low.startsWith('shared/') ? low.substr(7) : (low.startsWith('preload/') ? low.substr(8) : low);
			if (!sub.endsWith('.hxc') && !sub.endsWith('.hx')) continue;
			var isTopLevelScript:Bool = sub.startsWith('scripts/') && sub.indexOf('/', 8) < 0;
			var isHelper = sub.startsWith('scripts/modules/') || isTopLevelScript || sub.startsWith('source/') || !sub.contains('/');
			if (!isHelper) continue;
			if (sub.indexOf('freeplay') >= 0 || sub.indexOf('result') >= 0 || sub.indexOf('ending') >= 0
				|| sub.indexOf('gallery') >= 0 || sub.indexOf('menu') >= 0 || sub.indexOf('option') >= 0
				|| sub.indexOf('title') >= 0 || sub.indexOf('credit') >= 0 || sub.indexOf('debug') >= 0
				|| sub.indexOf('easter') >= 0 || sub.indexOf('sticker') >= 0 || sub.indexOf('story') >= 0
				|| sub.indexOf('album') >= 0 || sub.indexOf('charting') >= 0 || sub.indexOf('dialogue') >= 0)
				continue;

			var helperSrc:String = null;
			try
			{
				var hp = rootDir + '/' + rel;
				if (FileSystem.exists(hp))
				{
					var hst = FileSystem.stat(hp);
					if (hst != null && hst.size > 0 && hst.size < 262144)
						helperSrc = File.getContent(hp);
				}
			}
			catch (_:Dynamic) {}
			if (isCustomPauseScript(sub, helperSrc)) continue;

			var shouldScanModule = (modSongSlugCount <= 1);
			if (!shouldScanModule && helperSrc != null)
			{
				try
				{
					var modTxtLow = helperSrc.toLowerCase();
					for (slug in matchedSlugs.keys())
					{
						if (slug.length >= 2 && (modTxtLow.indexOf("'" + slug + "'") >= 0 || modTxtLow.indexOf('"' + slug + '"') >= 0))
						{
							shouldScanModule = true;
							break;
						}
					}
					if (!shouldScanModule)
					{
						var mentionsOtherSong = false;
						for (oslug in allModSongSlugs.keys())
						{
							if (!matchedSlugs.exists(oslug) && oslug.length >= 3
								&& (modTxtLow.indexOf("'" + oslug + "'") >= 0 || modTxtLow.indexOf('"' + oslug + '"') >= 0))
							{
								mentionsOtherSong = true;
								break;
							}
						}
						if (!mentionsOtherSong)
						{
							for (stKey in stagesSeen.keys())
							{
								if (stKey.length >= 3 && (modTxtLow.indexOf("'" + stKey + "'") >= 0 || modTxtLow.indexOf('"' + stKey + '"') >= 0))
								{
									shouldScanModule = true;
									break;
								}
							}
						}
					}
				}
				catch (_:Dynamic) {}
			}
			addRel(rel, shouldScanModule);
		}

		// parse referenced noteStyle JSONs (skip default 'funkin' unless overridden in mod)
		for (ns in noteStyles)
		{
			for (sp in subPrefixes)
			{
				var nsRel = lowerMap.get((sp + 'data/notestyles/$ns.json').toLowerCase());
				if (nsRel == null) continue;
				addRel(nsRel, false);
				try
				{
					var nsTxt = File.getContent(rootDir + '/' + nsRel);
					for (tok in extractQuotedStrings(nsTxt))
						addImageAcrossSubs(tok);
				}
				catch (_:Dynamic) {}
			}
		}

		// map script filename stems so Scripted*.init('ClassName', ...) and custom prop classes
		// resolve their .hxc/.hx source and pull their referenced assets into song-only transfers
		var scriptStemMap:Map<String, Array<String>> = new Map();
		for (rel in allFiles)
		{
			var low = rel.toLowerCase();
			if (!low.endsWith('.hxc') && !low.endsWith('.hx')) continue;
			var slash = low.lastIndexOf('/');
			var fname = (slash >= 0) ? low.substr(slash + 1) : low;
			var dot = fname.lastIndexOf('.');
			if (dot <= 0) continue;
			var stem = fname.substr(0, dot);
			var bucket = scriptStemMap.get(stem);
			if (bucket == null) { bucket = []; scriptStemMap.set(stem, bucket); }
			bucket.push(rel);
		}

		// iteratively resolve V-Slice stages, characters, and scripts
		var stageCursor = 0;
		var charCursor = 0;
		var scriptCursor = 0;
		var passes = 0;

		while (passes < 6 && (stageCursor < stagesQueue.length || charCursor < charsQueue.length || scriptCursor < scriptsToScan.length))
		{
			passes++;

			while (stageCursor < stagesQueue.length)
			{
				var stName = stagesQueue[stageCursor++];
				addAcrossSubs('data/stages/$stName.json');
				addAcrossSubs('data/stages/$stName.hxc');
				addAcrossSubs('data/stages/$stName.hx');
				addAcrossSubs('scripts/stages/$stName.hxc');
				addAcrossSubs('scripts/stages/$stName.hx');
				addDirAcrossSubs('scripts/stages/$stName', true);
				addAcrossSubs('stages/$stName.json');
				addAcrossSubs('stages/$stName.lua');
				addAcrossSubs('stages/$stName.hx');
				addAcrossSubs('stages/$stName.hxc');
				addDirAcrossSubs('images/stages/$stName', false);
				addDirAcrossSubs('images/$stName', false);
				for (sp in subPrefixes)
				{
					var stRel = lowerMap.get((sp + 'data/stages/$stName.json').toLowerCase());
					if (stRel == null) stRel = lowerMap.get((sp + 'stages/$stName.json').toLowerCase());
					if (stRel == null) continue;
					try
					{
						var stObj = parseLooseJson(File.getContent(rootDir + '/' + stRel));
						if (stObj != null)
						{
							if (Std.isOfType(stObj.props, Array))
							{
								for (pr in (cast stObj.props : Array<Dynamic>))
									if (pr != null && pr.assetPath != null) addImageAcrossSubs(Std.string(pr.assetPath));
							}
							if (Std.isOfType(stObj.objects, Array))
							{
								for (o in (cast stObj.objects : Array<Dynamic>))
									if (o != null && o.image != null) addImageAcrossSubs(Std.string(o.image));
							}
						}
					}
					catch (_:Dynamic) {}
				}
			}

			while (charCursor < charsQueue.length)
			{
				var chName = charsQueue[charCursor++];
				addAcrossSubs('data/characters/$chName.json');
				addAcrossSubs('data/characters/$chName.hxc');
				addAcrossSubs('data/characters/$chName.hx');
				addAcrossSubs('scripts/characters/$chName.hxc');
				addAcrossSubs('scripts/characters/$chName.hx');
				addDirAcrossSubs('scripts/characters/$chName', true);
				addAcrossSubs('characters/$chName.json');
				addAcrossSubs('characters/$chName.hxc');
				addAcrossSubs('characters/$chName.hx');
				addImageAcrossSubs('icons/icon-$chName');
				addImageAcrossSubs('icons/$chName');

				for (sp in subPrefixes)
				{
					var chRel = lowerMap.get((sp + 'data/characters/$chName.json').toLowerCase());
					if (chRel == null) chRel = lowerMap.get((sp + 'characters/$chName.json').toLowerCase());
					if (chRel == null) continue;
					try
					{
						var chObj = parseLooseJson(File.getContent(rootDir + '/' + chRel));
						if (chObj != null)
						{
							if (chObj.assetPath != null) addImageAcrossSubs(Std.string(chObj.assetPath));
							if (chObj.image != null)
								for (part in Std.string(chObj.image).split(',')) addImageAcrossSubs(part);
							if (chObj.healthIcon != null && chObj.healthIcon.id != null)
							{
								var ic = Std.string(chObj.healthIcon.id).trim();
								addImageAcrossSubs('icons/icon-$ic');
								addImageAcrossSubs('icons/$ic');
							}
							if (chObj.healthicon != null)
							{
								var ic = Std.string(chObj.healthicon).trim();
								addImageAcrossSubs('icons/icon-$ic');
								addImageAcrossSubs('icons/$ic');
							}
							if (Std.isOfType(chObj.animations, Array))
							{
								for (a in (cast chObj.animations : Array<Dynamic>))
									if (a != null && a.assetPath != null) addImageAcrossSubs(Std.string(a.assetPath));
							}
						}
					}
					catch (_:Dynamic) {}
				}
			}

			while (scriptCursor < scriptsToScan.length)
			{
				var scRel = scriptsToScan[scriptCursor++];
				try
				{
					var content = File.getContent(rootDir + '/' + scRel);
					var hasMusicSuffix = content.indexOf('musicSuffix') >= 0;
					for (tok in extractQuotedStrings(content))
					{
						addMediaAcrossSubs(tok);
						if (hasMusicSuffix && tok.startsWith('-') && tok.length >= 2 && tok.indexOf('/') < 0)
						{
							addAcrossSubs('music/breakfast$tok.ogg', false);
							addDirAcrossSubs('music/breakfast$tok', false);
						}
					}
					// root-level dynamic concatenation prefixes, e.g. Paths.getSparrowAtlas('holdCover' + color)
					var concatRe = ~/['"]([A-Za-z0-9_\/\-]{4,})['"]\s*\+/g;
					var cp = 0;
					while (concatRe.matchSub(content, cp))
					{
						var pref = concatRe.matched(1).trim().replace('\\', '/');
						while (pref.startsWith('/')) pref = pref.substr(1);
						var pLow = pref.toLowerCase();
						if (pLow.startsWith('images/')) { pref = pref.substr(7); pLow = pref.toLowerCase(); }
						var pSlash = pref.lastIndexOf('/');
						var pDir = (pSlash >= 0) ? pref.substr(0, pSlash) : '';
						var pStem = (pSlash >= 0) ? pref.substr(pSlash + 1).toLowerCase() : pLow;
						if ((pDir.length == 0 && pStem.length >= 6) || (pDir.length > 0 && pStem.length >= 3))
						{
							for (kind in ['images', 'sounds', 'music'])
							{
								for (sp in subPrefixes)
								{
									var dKey = (pDir.length > 0) ? (sp + kind + '/' + pDir).toLowerCase() : (sp + kind).toLowerCase();
									var bucket = dirPrefixes.get(dKey);
									if (bucket == null) continue;
									for (cand in bucket)
									{
										var cBase = cand.substr(cand.lastIndexOf('/') + 1).toLowerCase();
										if (!cBase.startsWith(pStem)) continue;
										if (cBase.endsWith('.png') || cBase.endsWith('.xml') || cBase.endsWith('.txt')
											|| cBase.endsWith('.ogg') || cBase.endsWith('.wav'))
											addRel(cand, false);
									}
								}
							}
						}
						var cm = concatRe.matchedPos();
						cp = cm.pos + cm.len;
					}
					// also resolve any custom stage prop or Scripted*.init(...) gameplay classes referenced by active scripts
					// (skip SubState/State scripts such as GameOver substates since online matches disable death screens)
					var propRe = ~/\bnew\s+([A-Z][A-Za-z0-9_]+)\s*\(/g;
					var pp = 0;
					while (propRe.matchSub(content, pp))
					{
						var clsName = propRe.matched(1);
						addAcrossSubs('scripts/stages/props/$clsName.hxc', true);
						addAcrossSubs('scripts/stages/props/$clsName.hx', true);
						var mp = propRe.matchedPos();
						var __next = mp.pos + mp.len; pp = (__next > pp) ? __next : (pp + 1);
					}
					var scriptedInitRe = ~/\bScripted(?:FlxSprite|FunkinSprite|FlxAtlasSprite|FlxRuntimeShader|FlxTypedSpriteGroup|Sprite|Bopper)\s*\.\s*init\s*\(\s*['"]([A-Za-z_][A-Za-z0-9_]*)['"]/g;
					var spPos = 0;
					while (scriptedInitRe.matchSub(content, spPos))
					{
						var scCls = scriptedInitRe.matched(1).trim();
						if (scCls.length > 0)
						{
							var matchedStems = scriptStemMap.get(scCls.toLowerCase());
							if (matchedStems != null)
								for (sRel in matchedStems)
									addRel(sRel, true);
							addAcrossSubs('$scCls.hxc', true);
							addAcrossSubs('$scCls.hx', true);
							addAcrossSubs('scripts/$scCls.hxc', true);
							addAcrossSubs('scripts/$scCls.hx', true);
							addAcrossSubs('scripts/stages/props/$scCls.hxc', true);
							addAcrossSubs('scripts/stages/props/$scCls.hx', true);
						}
						var sm = scriptedInitRe.matchedPos();
						var __next = sm.pos + sm.len; spPos = (__next > spPos) ? __next : (spPos + 1);
					}
				}
				catch (_:Dynamic) {}
			}
		}

		var out:Array<String> = [];
		for (k in selected.keys()) out.push(k);
		out.sort(Reflect.compare);
		return out;
	}

	static function collectLiteSongRelPaths(
		rootDir:String,
		allFiles:Array<String>,
		songSlug:String,
		diff:String,
		weekName:String,
		?baseCharJsonTexts:Map<String, String>,
		?baseStageJsonTexts:Map<String, String>,
		?voiceTrack:String = ''
	):Array<String>
	{
		if (backend.CNECompact.isCodenameDiskDir(rootDir))
			return collectCodenameLiteRelPaths(rootDir, allFiles, songSlug, diff);
		if (backend.VSliceModCompat.isVSliceDiskDir(rootDir))
		{
			// Hybrid Psych + V-Slice mods: mirror Song.hx priority!
			// If a native Psych chart exists for (songSlug, diff) and no V-Slice voiceTrack override is active,
			// stream the Psych files so Host and Guest run the exact same engine chart.
			var cleanVt = (voiceTrack != null) ? voiceTrack.trim().toLowerCase() : '';
			var hasNativePsychChart = false;
			if (cleanVt.length == 0 && songSlug != null && songSlug.length > 0)
			{
				var psSlug = backend.Paths.formatToSongPath(songSlug);
				var diffSlug = (diff != null && diff.trim().length > 0) ? backend.Paths.formatToSongPath(diff) : '';
				var wantChartA = (diffSlug.length > 0 && diffSlug != 'normal' && diffSlug != 'default')
					? 'data/$psSlug/$psSlug-$diffSlug.json'
					: 'data/$psSlug/$psSlug.json';
				var wantChartB = (diffSlug.length > 0) ? 'data/$psSlug/$psSlug-$diffSlug.json' : wantChartA;
				for (rel in allFiles)
				{
					var rl = rel.toLowerCase();
					if (rl == wantChartA || rl == wantChartB)
					{
						hasNativePsychChart = true;
						break;
					}
				}
			}
			if (!hasNativePsychChart)
				return collectVSliceLiteRelPaths(rootDir, allFiles, songSlug, diff, voiceTrack);
		}

		var lowerMap:Map<String, String> = new Map();
		var dirPrefixes:Map<String, Array<String>> = new Map();
		for (rel in allFiles)
		{
			var low = rel.toLowerCase();
			lowerMap.set(low, rel);
			var slash = low.lastIndexOf('/');
			while (slash > 0)
			{
				var dir = low.substr(0, slash);
				var bucket = dirPrefixes.get(dir);
				if (bucket == null)
				{
					bucket = [];
					dirPrefixes.set(dir, bucket);
				}
				bucket.push(rel);
				slash = dir.lastIndexOf('/');
			}
		}

		var selected:Map<String, Bool> = new Map();
		var charsQueue:Array<String> = [];
		var charsSeen:Map<String, Bool> = new Map();
		var stagesQueue:Array<String> = [];
		var stagesSeen:Map<String, Bool> = new Map();
		var scriptsToScan:Array<{rel:String, isGlobal:Bool}> = [];
		var scriptsSeen:Map<String, Bool> = new Map();
		var usedNoteTypes:Map<String, Bool> = new Map();
		var usedEvents:Map<String, Bool> = new Map();
		var isPixelStageSong = false;

		function addRel(rel:String, isGlobal:Bool = false)
		{
			if (rel == null || rel.length == 0) return;
			var canonical = lowerMap.get(rel.toLowerCase());
			if (canonical != null)
			{
				selected.set(canonical, true);
				var cl = canonical.toLowerCase();
				if ((cl.endsWith('.lua') || cl.endsWith('.hx') || cl.endsWith('.hxc') || (cl.startsWith('data/') && cl.endsWith('.xml'))) && !scriptsSeen.exists(canonical))
				{
					scriptsSeen.set(canonical, true);
					scriptsToScan.push({rel: canonical, isGlobal: isGlobal});
				}
			}
		}

		function addDir(dirLower:String)
		{
			var clean = dirLower.toLowerCase();
			while (clean.endsWith('/')) clean = clean.substr(0, clean.length - 1);
			var bucket = dirPrefixes.get(clean);
			if (bucket != null)
			{
				for (r in bucket) addRel(r);
			}
		}

		function addChar(name:String)
		{
			if (name == null) return;
			var clean = name.trim();
			if (clean.length == 0) return;
			var key = clean.toLowerCase();
			if (charsSeen.exists(key)) return;
			charsSeen.set(key, true);
			charsQueue.push(clean);
		}

		function addStage(name:String)
		{
			if (name == null) return;
			var clean = name.trim();
			if (clean.length == 0) return;
			var key = clean.toLowerCase();
			if (stagesSeen.exists(key)) return;
			stagesSeen.set(key, true);
			stagesQueue.push(clean);
		}

		function addNoteType(nt:String)
		{
			if (nt == null) return;
			var clean = nt.trim();
			if (clean.length == 0) return;
			usedNoteTypes.set(clean.toLowerCase(), true);
			addRel('custom_notetypes/$clean.lua');
			addRel('custom_notetypes/$clean.hx');
			addRel('custom_notetypes/$clean.hxc');
			addRel('custom_notetypes/$clean.txt');
		}

		function addCustomEvent(ev:String)
		{
			if (ev == null) return;
			var clean = ev.trim();
			if (clean.length == 0) return;
			usedEvents.set(clean.toLowerCase(), true);
			addRel('custom_events/$clean.lua');
			addRel('custom_events/$clean.hx');
			addRel('custom_events/$clean.hxc');
			addRel('custom_events/$clean.txt');
		}

		function addSongModchartFiles(slugOrName:String)
		{
			if (slugOrName == null) return;
			var rawClean = slugOrName.trim().toLowerCase();
			var normClean = backend.Paths.formatToSongPath(slugOrName);
			if (rawClean.length == 0 && normClean.length == 0) return;
			for (rel in allFiles)
			{
				var low = rel.toLowerCase();
				if (!low.startsWith('modcharts/')) continue;
				var rest = low.substr(10);
				var slash = rest.indexOf('/');
				if (slash > 0)
				{
					var fld = rest.substr(0, slash);
					var normFld = backend.Paths.formatToSongPath(fld);
					if (fld == rawClean || fld == normClean || (normClean.length > 0 && normFld == normClean))
						addRel(rel);
				}
				else
				{
					var dot = rest.lastIndexOf('.');
					var stem = dot > 0 ? rest.substr(0, dot) : rest;
					var normStem = backend.Paths.formatToSongPath(stem);
					if (stem == rawClean || stem == normClean || (normClean.length > 0 && normStem == normClean))
						addRel(rel);
				}
			}
		}

		function addImageRef(raw:String)
		{
			if (raw == null) return;
			var s = raw.trim().replace('\\', '/');
			while (s.startsWith('/')) s = s.substr(1);
			if (s.toLowerCase().startsWith('images/')) s = s.substr(7);
			var low = s.toLowerCase();
			if (low.endsWith('.png') || low.endsWith('.xml') || low.endsWith('.txt')) s = s.substr(0, s.length - 4);
			while (s.endsWith('/')) s = s.substr(0, s.length - 1);
			if (s.length == 0) return;

			addRel('images/$s.png');
			addRel('images/$s.xml');
			addRel('images/$s.txt');
			addRel('images/$s.json');

			// only expand a folder as a directory if it is an actual FlxAnimate TextureAtlas
			if (lowerMap.exists('images/${s.toLowerCase()}/animation.json'))
				addDir('images/$s');
		}

		var normRootPath = rootDir.replace('\\', '/');
		while (normRootPath.endsWith('/')) normRootPath = normRootPath.substr(0, normRootPath.length - 1);
		var rootSlashIdx = normRootPath.lastIndexOf('/');
		var modFolderNameLow = (rootSlashIdx >= 0 ? normRootPath.substr(rootSlashIdx + 1) : normRootPath).toLowerCase();

		function addMediaRefSingle(s:String, sl:String, allowBareVideo:Bool = false)
		{
			if (lowerMap.exists(sl)) addRel(s);
			addImageRef(s);

			var baseNoExt = s;
			var hasVideoExt = sl.endsWith('.mp4') || sl.endsWith('.mkv') || sl.endsWith('.mov') || sl.endsWith('.webm');
			if (sl.endsWith('.ogg') || sl.endsWith('.wav') || sl.endsWith('.mp4') || sl.endsWith('.mkv') || sl.endsWith('.mov'))
				baseNoExt = s.substr(0, s.length - 4);
			else if (sl.endsWith('.webm') || sl.endsWith('.frag') || sl.endsWith('.vert'))
				baseNoExt = s.substr(0, s.length - 5);

			addRel('sounds/$baseNoExt.ogg');
			addRel('sounds/$baseNoExt.wav');
			addRel('music/$baseNoExt.ogg');
			// only include videos when explicitly referenced via video API, path, or extension
			// so unrelated heavy MP4s never match bare song/character strings
			if (allowBareVideo || hasVideoExt || sl.startsWith('videos/'))
			{
				var vidSub = baseNoExt;
				if (sl.startsWith('videos/videos/')) vidSub = baseNoExt.substr(14);
				else if (sl.startsWith('videos/')) vidSub = baseNoExt.substr(7);
				addRel('videos/$vidSub.mp4');
				addRel('videos/$vidSub.webm');
				addRel('videos/$vidSub.mkv');
				addRel('videos/$vidSub.mov');
				addRel('videos/videos/$vidSub.mp4');
				addRel('videos/videos/$vidSub.webm');
				addRel('videos/videos/$vidSub.mkv');
				addRel('videos/videos/$vidSub.mov');
			}
			addRel('shaders/$baseNoExt.frag');
			addRel('shaders/$baseNoExt.vert');
			addRel('shaders/$baseNoExt.glsl');
			addRel('shaders/$baseNoExt.txt');
			addRel('fonts/$s');
			addRel('fonts/$s.ttf');
			addRel('fonts/$s.otf');
			addRel('$s.lua');
			addRel('$s.hx');
			addRel('$s.hxc');
			addRel('scripts/$s.lua');
			addRel('scripts/$s.hx');
			addRel('custom_events/$s.lua');
			addRel('custom_events/$s.hx');
			if (sl.startsWith('sounds/')) { addRel('$baseNoExt.ogg'); addRel('$baseNoExt.wav'); }
			if (sl.startsWith('music/')) addRel('$baseNoExt.ogg');
			if (sl.startsWith('shaders/')) { addRel('$baseNoExt.frag'); addRel('$baseNoExt.vert'); }
			if (sl.startsWith('fonts/')) addRel(s);
		}

		function addMediaRef(raw:String, allowBareVideo:Bool = false)
		{
			if (raw == null) return;
			var s = raw.trim().replace('\\', '/');
			while (s.startsWith('/')) s = s.substr(1);
			if (s.length == 0) return;
			var sl = s.toLowerCase();
			// Check the path verbatim first so subfolders sharing the mod folder name
			// (e.g. mods/TRIFUNKA/images/trifunka/...) are never stripped away;
			// also check with modFolder prefix stripped for explicit <mod>/<rel> paths.
			addMediaRefSingle(s, sl, allowBareVideo);
			if (modFolderNameLow.length > 0 && sl.startsWith(modFolderNameLow + '/'))
			{
				var stripped = s.substr(modFolderNameLow.length + 1);
				if (stripped.length > 0)
					addMediaRefSingle(stripped, stripped.toLowerCase(), allowBareVideo);
			}
		}

		// mod pack metadata + mod settings (getModSetting(...)) + week json
		addRel('pack.json');
		addRel('pack.png');
		addRel('pack.txt');
		addRel('settings.json');
		addRel('data/settings.json');
		addRel('_polymod_meta.json');
		addRel('_polymod_icon.png');
		if (weekName != null && weekName.trim().length > 0)
			addRel('weeks/${weekName.trim()}.json');

		var normSlug = songSlug != null ? backend.Paths.formatToSongPath(songSlug) : '';
		var normDiff = (diff != null && diff.trim().length > 0) ? backend.Paths.formatToSongPath(diff) : '';
		var isErectDiff = (normDiff == 'erect' || normDiff == 'nightmare');
		var wantedStemNorm = (normDiff.length > 0 && normDiff != 'normal') ? '$normSlug-$normDiff' : normSlug;
		var wantedChartName = '$wantedStemNorm.json';

		if (normSlug.length > 0)
		{
			var weekCandidates:Array<String> = [];
			if (weekName != null && weekName.trim().length > 0)
			{
				var wkExact = lowerMap.get(('weeks/${weekName.trim()}.json').toLowerCase());
				if (wkExact != null) weekCandidates.push(wkExact);
			}
			for (rel in allFiles)
			{
				var rl = rel.toLowerCase();
				if (rl.startsWith('weeks/') && rl.endsWith('.json') && !weekCandidates.contains(rel))
					weekCandidates.push(rel);
			}
			var foundWeekIcon = false;
			for (wRel in weekCandidates)
			{
				try
				{
					var wkObj:Dynamic = Json.parse(CoolUtil.stripBom(File.getContent(rootDir + '/' + wRel)));
					if (wkObj != null && Std.isOfType(wkObj.songs, Array))
					{
						for (sEntry in (cast wkObj.songs : Array<Dynamic>))
						{
							if (!Std.isOfType(sEntry, Array)) continue;
							var sArr:Array<Dynamic> = cast sEntry;
							if (sArr.length < 2 || sArr[0] == null) continue;
							var entrySlug = backend.Paths.formatToSongPath(Std.string(sArr[0]));
							if (entrySlug == normSlug || Std.string(sArr[0]).trim().toLowerCase() == normSlug)
							{
								addRel(wRel);
								var fpIcon:String = sArr[1] != null ? Std.string(sArr[1]).trim() : '';
								if (fpIcon.length > 0)
								{
									addImageRef('icons/icon-$fpIcon');
									addImageRef('icons/$fpIcon');
								}
								foundWeekIcon = true;
								break;
							}
						}
					}
				}
				catch (_:Dynamic) {}
				if (foundWeekIcon) break;
			}
		}

		var activeSongs:Map<String, Bool> = new Map();
		if (normSlug.length > 0) activeSongs.set(normSlug, true);
		if (songSlug != null && songSlug.trim().length > 0) activeSongs.set(songSlug.trim().toLowerCase(), true);
		var activeDiffs:Map<String, Bool> = new Map();
		if (normDiff.length > 0) activeDiffs.set(normDiff, true);
		else activeDiffs.set('normal', true);
		if (diff != null && diff.trim().length > 0) activeDiffs.set(diff.trim().toLowerCase(), true);

		var otherDiffSuffixes:Map<String, Bool> = new Map();
		var songAudioCandidates:Array<{rel:String, isBaseSlug:Bool}> = [];
		var referencedAudioSuffixes:Map<String, Bool> = new Map();
		var hasDynamicIntroSuffix = false;
		var literalIntroSuffixes:Map<String, Bool> = new Map();

		// song data folder (only selected difficulty chart JSON + events/dialogue/metadata/scripts)
		var foundExactChart = false;
		var fallbackChart = '';
		for (rel in allFiles)
		{
			var low = rel.toLowerCase();
			if (low.startsWith('data/'))
			{
				var rest = rel.substr(5);
				var slash = rest.indexOf('/');
				if (slash > 0)
				{
					var folder = rest.substr(0, slash);
					if (folder.toLowerCase() == normSlug || backend.Paths.formatToSongPath(folder) == normSlug)
					{
						var filePart = rest.substr(slash + 1).toLowerCase();
						if (filePart.endsWith('.json'))
						{
							var cleanStem = filePart.substr(0, filePart.length - 5);
							var normCleanStem = backend.Paths.formatToSongPath(cleanStem);
							if (filePart == wantedChartName || normCleanStem == wantedStemNorm)
							{
								foundExactChart = true;
								addRel(rel);
							}
							else if (filePart.indexOf('event') >= 0 || filePart.indexOf('dialogue') >= 0 || filePart.indexOf('metadata') >= 0 || filePart.indexOf('-chart') >= 0 || filePart.indexOf('modchart') >= 0)
							{
								addRel(rel);
							}
							else
							{
								if (normSlug.length > 0 && normCleanStem.startsWith(normSlug + '-'))
								{
									var dSfx = normCleanStem.substr(normSlug.length + 1);
									if (dSfx.length > 0 && !activeDiffs.exists(dSfx))
										otherDiffSuffixes.set(dSfx, true);
								}
								if (filePart == '$normSlug.json' || normCleanStem == normSlug || fallbackChart.length == 0)
									fallbackChart = rel;
							}
						}
						else
						{
							addRel(rel);
						}
					}
				}
			}
			else if (low.startsWith('songs/'))
			{
				var rest = rel.substr(6);
				var slash = rest.indexOf('/');
				if (slash > 0)
				{
					var folder = rest.substr(0, slash);
					if (folder.toLowerCase() == normSlug || backend.Paths.formatToSongPath(folder) == normSlug)
						songAudioCandidates.push({rel: rel, isBaseSlug: true});
				}
			}
			else if (low.startsWith('videos/'))
			{
				var rest = rel.substr(7);
				var slash = rest.indexOf('/');
				if (slash > 0)
				{
					// song-scoped video subfolder (e.g. videos/toast/*.mp4, videos/tomato-town/*.mp4)
					var folder = rest.substr(0, slash);
					if (folder.toLowerCase() == normSlug || backend.Paths.formatToSongPath(folder) == normSlug)
						addRel(rel);
				}
				else if (normSlug.length > 0)
				{
					// direct song-named video at videos root (e.g. videos/<songSlug>.mp4)
					var dot = rest.lastIndexOf('.');
					var stem = dot > 0 ? rest.substr(0, dot) : rest;
					if (stem.toLowerCase() == normSlug || backend.Paths.formatToSongPath(stem) == normSlug)
						addRel(rel);
				}
			}
		}
		if (!foundExactChart && fallbackChart.length > 0)
			addRel(fallbackChart);
		addSongModchartFiles(normSlug);
		if (songSlug != null && songSlug.trim().length > 0)
			addSongModchartFiles(songSlug);

		// do not blindly pull entire images/noteskins/ or images/notesplashes/ folders - song-specific skins
		addImageRef('NOTE_assets');
		addImageRef('noteSkins/NOTE_assets');
		addImageRef('noteSkins/NOTE_assets-nocolor');
		addImageRef('pixelUI/NOTE_assets');
		addImageRef('pixelUI/NOTE_assetsENDS');
		addImageRef('pixelUI/noteSkins/NOTE_assets');
		addImageRef('pixelUI/noteSkins/NOTE_assetsENDS');
		addImageRef('noteSplashes');
		addImageRef('noteSplashes/noteSplashes');
		// include custom rating/judgement, combo & digit overrides (e.g. images/sick.png, images/num0.png)
		for (rName in ['sick', 'good', 'bad', 'shit', 'marvelous', 'combo', 'num0', 'num1', 'num2', 'num3', 'num4', 'num5', 'num6', 'num7', 'num8', 'num9'])
		{
			addImageRef(rName);
			addImageRef('pixelUI/$rName-pixel');
			addImageRef('${rName}-pixel');
		}

		// also include whitespace-tolerant legacy root noteSplashes
		function addFuzzySplashInImages(targetBase:String)
		{
			if (targetBase == null) return;
			var clean = targetBase.trim().replace('\\', '/').toLowerCase();
			while (clean.startsWith('/')) clean = clean.substr(1);
			if (clean.startsWith('images/')) clean = clean.substr(7);
			if (clean.endsWith('.png') || clean.endsWith('.xml') || clean.endsWith('.json') || clean.endsWith('.txt'))
				clean = clean.substr(0, clean.length - 4).trim();
			if (clean.length == 0) return;
			for (r in allFiles)
			{
				var rl = r.toLowerCase();
				if (!rl.startsWith('images/')) continue;
				var rest = rl.substr(7);
				var dot = rest.lastIndexOf('.');
				if (dot <= 0) continue;
				var ext = rest.substr(dot);
				if (ext != '.png' && ext != '.xml' && ext != '.json' && ext != '.txt') continue;
				var stem = rest.substr(0, dot);
				var slash = stem.lastIndexOf('/');
				var normStem = (slash >= 0) ? (stem.substr(0, slash + 1) + stem.substr(slash + 1).trim()) : stem.trim();
				if (normStem == clean || normStem == 'notesplashes/' + clean)
					addRel(r);
			}
		}
		addFuzzySplashInImages('noteSplashes');

		// custom LoadingState script & overrides
		addRel('data/LoadingScreen.hx', true);
		addRel('data/LoadingScreen.hxc', true);
		addDir('images/menuextend/loadingstate');
		addImageRef('funkay');
		addRel('fonts/loadScreen.ttf');
		addRel('fonts/loadScreen.otf');
		addRel('fonts/loadScreenBold.ttf');
		addRel('data/loadingTips.txt');
		addRel('data/loadingTips.json');

		// global scripts in scripts/ (small code files; asset scan is branch-filtered for THIS song)
		// + shader text files in shaders/ (~1-4 KB each) so dynamic / modchart.xml shaders never fail on guests
		for (rel in allFiles)
		{
			var low = rel.toLowerCase();
			if (low.startsWith('scripts/') && (low.endsWith('.lua') || low.endsWith('.hx') || low.endsWith('.hxc')))
			{
				var scSrc:String = null;
				try
				{
					var sp = rootDir + '/' + rel;
					if (FileSystem.exists(sp))
					{
						var sst = FileSystem.stat(sp);
						if (sst != null && sst.size > 0 && sst.size < 262144)
							scSrc = File.getContent(sp);
					}
				}
				catch (_:Dynamic) {}
				if (isCustomPauseScript(low, scSrc)) continue;
				addRel(rel, true);
			}
			else if (low.startsWith('shaders/') && (low.endsWith('.frag') || low.endsWith('.vert') || low.endsWith('.glsl') || low.endsWith('.txt')))
				addRel(rel, false);
		}

		var songJsons:Array<String> = [];
		for (k in selected.keys())
		{
			var kl = k.toLowerCase();
			if (kl.startsWith('data/') && kl.endsWith('.json'))
				songJsons.push(k);
		}

		var eventArgTokens:Array<String> = [];
		var eventArgTokenSeen:Map<String, Bool> = new Map();
		function recordEventArgTokens(raw:String)
		{
			if (raw == null) return;
			var trimmed = raw.trim();
			if (trimmed.length == 0) return;
			for (part in trimmed.split(','))
			{
				var tok = part.trim();
				while (tok.startsWith('/') || tok.startsWith('"') || tok.startsWith("'")) tok = tok.substr(1);
				while (tok.endsWith('/') || tok.endsWith('"') || tok.endsWith("'")) tok = tok.substr(0, tok.length - 1);
				if (tok.length < 2) continue;
				var low = tok.toLowerCase();
				if (low == 'true' || low == 'false' || low == 'null' || low == 'nil') continue;
				if (!Math.isNaN(Std.parseFloat(tok)) && ~/^-?\d+(?:\.\d+)?$/.match(tok)) continue;
				if (!eventArgTokenSeen.exists(low))
				{
					eventArgTokenSeen.set(low, true);
					eventArgTokens.push(tok);
				}
				// event-name-agnostic: if ANY event argument matches an existing mod character JSON, pull it
				if (lowerMap.exists('characters/$low.json'))
					addChar(tok);
			}
		}

		function parseEventTuple(evName:Dynamic, v1:Dynamic, v2:Dynamic)
		{
			var rawEv = evName != null ? Std.string(evName).trim() : '';
			var en = rawEv.toLowerCase();
			var s1 = v1 != null ? Std.string(v1).trim() : '';
			var s2 = v2 != null ? Std.string(v2).trim() : '';
			if (rawEv.length > 0) addCustomEvent(rawEv);
			recordEventArgTokens(s1);
			recordEventArgTokens(s2);
			if (en == 'change character' && s2.length > 0) addChar(s2);
			else if (en.indexOf('stage') >= 0 && s1.length > 0)
			{
				var stagePart = s1.split(',')[0].trim();
				if (stagePart.length > 0) addStage(stagePart);
			}
			else if (en.indexOf('video') >= 0 || en.indexOf('vid') >= 0 || en.indexOf('cutscene') >= 0 || en.indexOf('movie') >= 0)
			{
				if (s1.length > 0) addMediaRef(s1, true);
				if (s2.length > 0) addMediaRef(s2, true);
			}
			else if (en.indexOf('sound') >= 0 && s1.length > 0) addMediaRef(s1);
		}

		var primaryUsesNormSlug = false;
		var shouldPruneBaseAudio = false;
		for (jRel in songJsons)
		{
			try
			{
				var baseFile = jRel.substr(jRel.lastIndexOf('/') + 1).toLowerCase();
				var isAuxJson = (baseFile == 'events.json' || baseFile.indexOf('dialogue') >= 0 || baseFile.indexOf('metadata') >= 0);
				var parsed:Dynamic = parseLooseJson(File.getContent(rootDir + '/' + jRel));
				if (parsed == null) continue;
				var songObj:Dynamic = (parsed.song != null && !Std.isOfType(parsed.song, String)) ? parsed.song : parsed;

				if (!isAuxJson && songObj.song != null && Std.isOfType(songObj.song, String))
				{
					var sn = Std.string(songObj.song).trim();
					if (sn.length > 0)
					{
						var internalSlug = backend.Paths.formatToSongPath(sn);
						activeSongs.set(sn.toLowerCase(), true);
						activeSongs.set(internalSlug, true);
						if (internalSlug == normSlug)
							primaryUsesNormSlug = true;

						// if the chart's internal SONG.song differs from the week folder slug (e.g. data/split/split-ex.json
						if (internalSlug.length > 0 && internalSlug != normSlug)
						{
							addSongModchartFiles(sn);
							addSongModchartFiles(internalSlug);
							var addedInternalSongAudio = false;
							for (rel in allFiles)
							{
								var low = rel.toLowerCase();
								if (low.startsWith('data/'))
								{
									var rest = rel.substr(5);
									var slash = rest.indexOf('/');
									if (slash > 0)
									{
										var folder = rest.substr(0, slash);
										if (folder.toLowerCase() == internalSlug || backend.Paths.formatToSongPath(folder) == internalSlug)
										{
											var filePart = rest.substr(slash + 1).toLowerCase();
											if (!filePart.endsWith('.json') || filePart == 'events.json' || filePart.indexOf('dialogue') >= 0 || filePart.indexOf('metadata') >= 0)
												addRel(rel);
										}
									}
								}
								else if (low.startsWith('songs/'))
								{
									var rest = rel.substr(6);
									var slash = rest.indexOf('/');
									if (slash > 0)
									{
										var folder = rest.substr(0, slash);
										if (folder.toLowerCase() == internalSlug || backend.Paths.formatToSongPath(folder) == internalSlug)
										{
											var filePart = rest.substr(slash + 1).toLowerCase();
											songAudioCandidates.push({rel: rel, isBaseSlug: false});
											if (filePart.endsWith('.ogg')) addedInternalSongAudio = true;
										}
									}
								}
								else if (low.startsWith('videos/'))
								{
									var rest = rel.substr(7);
									var slash = rest.indexOf('/');
									if (slash > 0)
									{
										var folder = rest.substr(0, slash);
										if (folder.toLowerCase() == internalSlug || backend.Paths.formatToSongPath(folder) == internalSlug)
											addRel(rel);
									}
								}
							}
							if (addedInternalSongAudio)
								shouldPruneBaseAudio = true;
						}
						else if (normDiff.length > 0 && normDiff != 'normal' && normDiff != 'easy' && normDiff != 'hard')
						{
							var diffSlug = '$normSlug-$normDiff';
							for (rel in allFiles)
							{
								var low = rel.toLowerCase();
								if (low.startsWith('songs/'))
								{
									var rest = rel.substr(6);
									var slash = rest.indexOf('/');
									if (slash > 0)
									{
										var folder = rest.substr(0, slash);
										if (folder.toLowerCase() == diffSlug || backend.Paths.formatToSongPath(folder) == diffSlug)
											addRel(rel);
									}
								}
							}
						}
					}
				}
				if (songObj.player1 != null) addChar(Std.string(songObj.player1));
				if (songObj.player2 != null) addChar(Std.string(songObj.player2));
				if (songObj.gfVersion != null) addChar(Std.string(songObj.gfVersion));
				if (songObj.player3 != null) addChar(Std.string(songObj.player3));
				var resolvedStageName:String = (songObj.stage != null && Std.string(songObj.stage).trim().length > 0)
					? Std.string(songObj.stage).trim()
					: backend.StageData.vanillaSongStage(normSlug);
				addStage(resolvedStageName);
				if (songObj.arrowSkin != null && Std.string(songObj.arrowSkin).trim().length > 0)
				{
					var as = Std.string(songObj.arrowSkin).trim();
					addImageRef(as);
					addImageRef('noteSkins/$as');
				}
				if (songObj.splashSkin != null && Std.string(songObj.splashSkin).trim().length > 0)
				{
					var ss = Std.string(songObj.splashSkin).trim();
					addImageRef(ss);
					addImageRef('noteSplashes/$ss');
					addFuzzySplashInImages(ss);
				}

				// extract only noteTypes actually placed in this chart
				if (Std.isOfType(songObj.notes, Array))
				{
					for (sec in (cast songObj.notes : Array<Dynamic>))
					{
						if (sec == null || !Std.isOfType(sec.sectionNotes, Array)) continue;
						for (noteRow in (cast sec.sectionNotes : Array<Dynamic>))
						{
							if (Std.isOfType(noteRow, Array))
							{
								var nr:Array<Dynamic> = cast noteRow;
								if (nr.length >= 4 && nr[3] != null && Std.isOfType(nr[3], String))
								{
									var nt = Std.string(nr[3]).trim();
									if (nt.length > 0) addNoteType(nt);
								}
							}
						}
					}
				}

				// extract only events actually placed in this chart / events.json
				var evArr:Dynamic = songObj.events != null ? songObj.events : parsed.events;
				if (Std.isOfType(evArr, Array))
				{
					for (evGroup in (cast evArr : Array<Dynamic>))
					{
						if (Std.isOfType(evGroup, Array))
						{
							var g:Array<Dynamic> = cast evGroup;
							if (g.length >= 2 && Std.isOfType(g[1], Array))
							{
								for (sub in (cast g[1] : Array<Dynamic>))
								{
									if (Std.isOfType(sub, Array))
									{
										var sa:Array<Dynamic> = cast sub;
										if (sa.length >= 1) parseEventTuple(sa[0], sa.length >= 2 ? sa[1] : '', sa.length >= 3 ? sa[2] : '');
									}
								}
							}
						}
					}
				}
			}
			catch (_:Dynamic) {}
		}

		// defer pruning base songs/<normSlug>/* candidates if no primary chart JSON uses normSlug
		// and a primary chart explicitly redirected to a dedicated songs/<internalSlug>/* folder
		if (shouldPruneBaseAudio && !primaryUsesNormSlug)
		{
			var keptAudio:Array<{rel:String, isBaseSlug:Bool}> = [];
			for (ac in songAudioCandidates)
				if (!ac.isBaseSlug) keptAudio.push(ac);
			songAudioCandidates = keptAudio;
		}

		// iteratively resolve stages -> active scripts -> characters -> shaders/fonts/images/sounds/videos
		var stageCursor = 0;
		var scriptCursor = 0;
		var charCursor = 0;
		var passes = 0;

		var addCharCallRe = ~/(?:addCharacterToList\s*\(\s*['"]([^'"]+)['"]|triggerEvent\s*\(\s*['"]Change Character[^'"]*['"]\s*,\s*['"][^'"]*['"]\s*,\s*['"]([^'"]+)['"]|new\s+(?:Character|Boyfriend)\s*\(\s*[^,\r\n]+,\s*[^,\r\n]+,\s*['"]([^'"]+)['"])/gi;
		var createInstCharRe = ~/createInstance\s*\([^,\r\n]+,\s*['"](?:objects\.)?(?:Character|Boyfriend)['"]\s*,\s*\{[^}\r\n]*['"]([A-Za-z0-9_.\-\/ ]+)['"]/gi;
		var trigEvRe = ~/triggerEvent\s*\(\s*['"]([^'"]+)['"](?:\s*,\s*['"]([^'"]*)['"](?:\s*,\s*['"]([^'"]*)['"])?)?/g;
		var loadEvRe = ~/loadEvent['"]?\s*,\s*\{\s*['"]([^'"]+)['"]|loadEvent\s*\(\s*['"]([^'"]+)['"]/g;
		var addScriptDynRe = ~/(?:addLuaScript|addHScript|importScript)\s*\(\s*['"]([A-Za-z0-9_\-\/\s]+)['"](?:\s*\.\.\s*([^\)\r\n]+))?/g;
		var dynPrefixRe = ~/['"]([A-Za-z0-9_\-\s]+\/[A-Za-z0-9_\-\/\s]+)['"]\s*(?:\.\.|\+)\s*([A-Za-z_][A-Za-z0-9_]*)?/g;
		var dynMidRe = ~/['"]([A-Za-z0-9_\-\/\s]+\/)['"]\s*(?:\.\.|\+)\s*[^'"\r\n]+?(?:\.\.|\+)\s*['"](\/[A-Za-z0-9_\-\/\s\.]+)['"]/g;
		var mediaDynPrefRe = ~/(?:makeLuaSprite|makeAnimatedLuaSprite|loadGraphic|loadFrames|precacheImage|playSound|precacheSound|playMusic|precacheMusic)\s*\(\s*(?:[^,\r\n]+,\s*)?['"]([A-Za-z0-9_\-\/\s]+\/)['"]\s*(?:\.\.|\+)/gi;
		var mediaDynPrefixes:Array<String> = [];
		var mediaDynPrefSeen:Map<String, Bool> = new Map();
		var scriptQuotedTokens:Array<String> = [];
		var scriptQuotedSeen:Map<String, Bool> = new Map();
		var anyScriptUsesVideoApi = false;

		while (passes < 8 && (stageCursor < stagesQueue.length || scriptCursor < scriptsToScan.length || charCursor < charsQueue.length))
		{
			passes++;

			while (stageCursor < stagesQueue.length)
			{
				var stName = stagesQueue[stageCursor++];
				addRel('stages/$stName.json');
				addRel('stages/$stName.lua');
				addRel('stages/$stName.hx');
				addRel('stages/$stName.hxc');
				addRel('data/stages/$stName.json');
				addRel('data/stages/$stName.lua');
				addRel('data/stages/$stName.hx');
				addRel('data/stages/$stName.hxc');
				addRel('scripts/stages/$stName.lua');
				addRel('scripts/stages/$stName.hx');
				addRel('scripts/stages/$stName.hxc');
				addDir('stages/${stName.toLowerCase()}');
				addDir('images/stages/${stName.toLowerCase()}');
				addDir('images/${stName.toLowerCase()}');
				for (vExt in ['.mp4', '.webm', '.mkv', '.mov'])
					addRel('videos/$stName$vExt');

				var stJson = lowerMap.get('stages/${stName.toLowerCase()}.json');
				var stRaw:String = null;
				if (stJson != null)
				{
					try { stRaw = File.getContent(rootDir + '/' + stJson); } catch (_:Dynamic) {}
				}
				else if (baseStageJsonTexts != null)
				{
					stRaw = baseStageJsonTexts.get(stName.toLowerCase());
				}
				if (stRaw != null)
				{
					try
					{
						var stObj:Dynamic = parseLooseJson(stRaw);
						if (stObj != null)
						{
							if (stObj.isPixelStage == true) isPixelStageSong = true;
							if (Std.isOfType(stObj.objects, Array))
							{
								for (o in (cast stObj.objects : Array<Dynamic>))
									if (o != null && o.image != null) addImageRef(Std.string(o.image));
							}
						}
					}
					catch (_:Dynamic) {}
				}
			}

			// resolve characters before global scripts so dadName / boyfriendName checks have full char list
			while (charCursor < charsQueue.length)
			{
				var chName = charsQueue[charCursor++];
				if (!lowerMap.exists('characters/${chName.toLowerCase()}.json'))
				{
					var chTrim = chName.trim().toLowerCase();
					var altForms:Array<String> = [];
					if (chTrim.indexOf('_') >= 0) altForms.push(chTrim.replace('_', '-'));
					if (chTrim.indexOf('-') >= 0) altForms.push(chTrim.replace('-', '_'));
					for (al in altForms)
					{
						if (lowerMap.exists('characters/$al.json'))
							addChar(al);
					}
				}
				addRel('characters/$chName.json');
				addRel('characters/$chName.lua');
				addRel('characters/$chName.hx');
				if (lowerMap.exists('characters/${chName.toLowerCase()}-dead.json')) addChar('$chName-dead');

				// also inspect base-game character JSON when a mod uses a base character (e.g. gf-pixel)
				var chJson = lowerMap.get('characters/${chName.toLowerCase()}.json');
				var chRaw:String = null;
				if (chJson != null)
				{
					try { chRaw = File.getContent(rootDir + '/' + chJson); } catch (_:Dynamic) {}
				}
				else if (baseCharJsonTexts != null)
				{
					chRaw = baseCharJsonTexts.get(chName.toLowerCase());
				}
				if (chRaw != null)
				{
					try
					{
						var chObj:Dynamic = parseLooseJson(chRaw);
						if (chObj != null)
						{
							if (chObj.image != null)
							{
								for (part in Std.string(chObj.image).split(',')) addImageRef(part);
							}
							if (chObj.healthicon != null)
							{
								var ic = Std.string(chObj.healthicon).trim();
								addImageRef('icons/icon-$ic');
								addImageRef('icons/$ic');
							}
						}
					}
					catch (_:Dynamic) {}
				}
			}

			while (scriptCursor < scriptsToScan.length)
			{
				var scEntry = scriptsToScan[scriptCursor++];
				try
				{
					var content = File.getContent(rootDir + '/' + scEntry.rel);
					var scLow = scEntry.rel.toLowerCase();
					// skip pure story-only dialogue scripts so online matches never dump huge story-only packs;
					// never drop cutscene/dialogue scripts that contain an else branch (freeplay + story combined)
					var scBase = scLow.substr(scLow.lastIndexOf('/') + 1);
					var hasElseBranch = (content.indexOf('else') >= 0);
					var isStoryOnlyDialogue = (!hasElseBranch
						&& (scBase == 'dialogue.lua' || scBase == 'dialogue.hx' || scBase == 'dialogue.hxc'
							|| scBase == 'dialogo.lua' || scBase == 'dialogo.hx' || scBase == 'dialogo.hxc')
						&& (content.indexOf('not isStoryMode') >= 0 || content.indexOf('!isStoryMode') >= 0 || content.indexOf('!PlayState.isStoryMode') >= 0));
					if (isStoryOnlyDialogue) continue;

					var isHxFile = scLow.endsWith('.hx') || scLow.endsWith('.hxc');
					var scanTxt = filterGlobalScriptForSong(content, activeSongs, usedNoteTypes, charsSeen, stagesSeen, isHxFile, activeDiffs);

					var varAudRe = ~/(?:inst|voices)-([A-Za-z0-9_]+)|Paths\.voices\s*\([^,\r\n]+,\s*['"]([A-Za-z0-9_\-]+)['"]/gi;
					var vpAud = 0;
					while (varAudRe.matchSub(scanTxt, vpAud))
					{
						var s1 = varAudRe.matched(1);
						var s2 = varAudRe.matched(2);
						if (s1 != null && s1.length > 0) referencedAudioSuffixes.set(s1.toLowerCase(), true);
						if (s2 != null && s2.length > 0) referencedAudioSuffixes.set(s2.toLowerCase(), true);
						var mpa = varAudRe.matchedPos();
						var __next = mpa.pos + mpa.len; vpAud = (__next > vpAud) ? __next : (vpAud + 1);
					}

					var introLitRe = ~/introSoundsSuffix\s*=\s*['"]([^'"]*)['"]/g;
					var ipLit = 0;
					while (introLitRe.matchSub(scanTxt, ipLit))
					{
						literalIntroSuffixes.set(introLitRe.matched(1).trim().toLowerCase(), true);
						var mpi = introLitRe.matchedPos();
						var __next = mpi.pos + mpi.len; ipLit = (__next > ipLit) ? __next : (ipLit + 1);
					}
					var introAnyRe = ~/introSoundsSuffix\s*=\s*([^;\r\n]+)/g;
					var ipAny = 0;
					while (introAnyRe.matchSub(scanTxt, ipAny))
					{
						var rhsIntro = introAnyRe.matched(1).trim();
						if (!(rhsIntro.startsWith("'") && rhsIntro.endsWith("'")) && !(rhsIntro.startsWith('"') && rhsIntro.endsWith('"')))
							hasDynamicIntroSuffix = true;
						var mpa2 = introAnyRe.matchedPos();
						var __next = mpa2.pos + mpa2.len; ipAny = (__next > ipAny) ? __next : (ipAny + 1);
					}

					// explicit addCharacterToList / triggerEvent('Change Character',...) / new character
					var p = 0;
					while (addCharCallRe.matchSub(scanTxt, p))
					{
						var c1 = addCharCallRe.matched(1);
						var c2 = addCharCallRe.matched(2);
						var c3 = addCharCallRe.matched(3);
						if (c1 != null && c1.length > 0) addChar(c1);
						if (c2 != null && c2.length > 0) addChar(c2);
						if (c3 != null && c3.length > 0) addChar(c3);
						var mp = addCharCallRe.matchedPos();
						var __next = mp.pos + mp.len; p = (__next > p) ? __next : (p + 1);
					}
					// Lua Psych 1.0 createInstance('tag', 'objects.Character', {x, y, 'charName'})
					p = 0;
					while (createInstCharRe.matchSub(scanTxt, p))
					{
						var ciChar = createInstCharRe.matched(1);
						if (ciChar != null && ciChar.length > 0) addChar(ciChar);
						var mp = createInstCharRe.matchedPos();
						var __next = mp.pos + mp.len; p = (__next > p) ? __next : (p + 1);
					}

					// explicit triggerEvent('EventName',...) -> include that custom event script + capture arg tokens
					p = 0;
					while (trigEvRe.matchSub(scanTxt, p))
					{
						var evN = trigEvRe.matched(1);
						if (evN != null && evN.length > 0)
						{
							addCustomEvent(evN);
							if (evN.toLowerCase().indexOf('stage') >= 0)
							{
								var evV1:String = null;
								try { evV1 = trigEvRe.matched(2); } catch (_:Dynamic) {}
								if (evV1 != null && evV1.trim().length > 0)
									addStage(evV1.split(',')[0].trim());
							}
						}
						try { recordEventArgTokens(trigEvRe.matched(2)); } catch (_:Dynamic) {}
						try { recordEventArgTokens(trigEvRe.matched(3)); } catch (_:Dynamic) {}
						var mp = trigEvRe.matchedPos();
						var __next = mp.pos + mp.len; p = (__next > p) ? __next : (p + 1);
					}

					// dynamic event helper calls (e.g. callScript('scripts/loadEvents', 'loadEvent', {'ca burst'}))
					p = 0;
					while (loadEvRe.matchSub(scanTxt, p))
					{
						var ev1 = loadEvRe.matched(1);
						var ev2 = loadEvRe.matched(2);
						if (ev1 != null && ev1.length > 0) addCustomEvent(ev1);
						if (ev2 != null && ev2.length > 0) addCustomEvent(ev2);
						var mp = loadEvRe.matchedPos();
						var __next = mp.pos + mp.len; p = (__next > p) ? __next : (p + 1);
					}

					// dynamic script loaders (e.g. addLuaScript('modcharts/'.. songName) or addHScript('scripts/foo'))
					p = 0;
					while (addScriptDynRe.matchSub(scanTxt, p))
					{
						var scPath = addScriptDynRe.matched(1).trim().replace('\\', '/');
						while (scPath.startsWith('/')) scPath = scPath.substr(1);
						var scRhs = addScriptDynRe.matched(2);
						if (scRhs == null || scRhs.trim().length == 0)
						{
							addRel('$scPath.lua');
							addRel('$scPath.hx');
							addRel('$scPath.hxc');
						}
						else if (scPath.toLowerCase() == 'modcharts/')
						{
							for (sKey in activeSongs.keys()) addSongModchartFiles(sKey);
						}
						else if (scPath.toLowerCase() == 'data/')
						{
							for (sKey in activeSongs.keys())
							{
								var ns = backend.Paths.formatToSongPath(sKey);
								if (ns.length > 0) addDir('data/$ns');
							}
						}
						else if (scPath.endsWith('/') && scPath.length >= 4)
						{
							var pLow = scPath.toLowerCase();
							if (pLow != 'custom_events/' && pLow != 'custom_notetypes/'
								&& pLow != 'stages/' && pLow != 'characters/' && pLow != 'scripts/'
								&& pLow != 'weeks/' && pLow != 'shaders/' && pLow != 'images/' && pLow != 'songs/')
								addDir(pLow.substr(0, pLow.length - 1));
						}
						var mp = addScriptDynRe.matchedPos();
						var __next = mp.pos + mp.len; p = (__next > p) ? __next : (p + 1);
					}

					// dynamic path concatenation prefixes that include a subfolder slash (e.g. 'ui/combo/' + comboStyle)
					p = 0;
					while (dynPrefixRe.matchSub(scanTxt, p))
					{
						var pref = dynPrefixRe.matched(1).trim().replace('\\', '/').toLowerCase();
						var rhsVar:String = null;
						try { rhsVar = dynPrefixRe.matched(2); } catch (_:Dynamic) {}
						while (pref.startsWith('/')) pref = pref.substr(1);
						if (pref.length >= 4 && pref.indexOf('/') > 0)
						{
							var imgPref = pref.startsWith('images/') ? pref : ('images/' + pref);
							var sndPref = pref.startsWith('sounds/') ? pref : ('sounds/' + pref);
							var vidPref = pref.startsWith('videos/') ? pref : ('videos/' + pref);
							// never blindly fan out cross-mod dialogue/ folders (Story-Mode only in online Freeplay)
							var isDialogueFanout = (imgPref.indexOf('/dialogue/') >= 0 || imgPref.indexOf('dialogue/') == 0 || sndPref.indexOf('dialogue/') >= 0);
							if (!isDialogueFanout)
							{
								// if concatenating a trailing-slash folder with a local string var (e.g. 'ui/combo/' + styleVar)
								// resolve only the active song's effective string value(s) instead of dumping every style folder
								var resolvedSubVals:Array<String> = null;
								if (pref.endsWith('/') && rhsVar != null && rhsVar.length >= 2)
								{
									var isForLoopVar:Bool = new EReg('\\bfor\\s*\\(?\\s*' + rhsVar + '\\b', '').match(scanTxt);
									if (!isForLoopVar)
									{
										var vals:Array<String> = [];
										var valSeen:Map<String, Bool> = new Map();
										// ignoring overwritten top-level defaults while keeping distinct values inside unresolved branches
										var assignLineRe = new EReg('^\\s*(?:(?:var|local)\\s+)?' + rhsVar + '(?:\\s*:\\s*String)?\\s*=\\s*[\'"]([^\'"]+)[\'"]', '');
										var condOpenRe = ~/^\s*(?:if\b|else\b|elseif\b|switch\b|case\b)/;
										var scanLines = scanTxt.split('\n');
										var lastUncond:String = null;
										var condVals:Array<String> = [];
										var condSeen:Map<String, Bool> = new Map();
										var condDepth = 0;
										var condEndsSameLineRe = ~/\bend\b\s*$/;
										for (sLine in scanLines)
										{
											var tr = sLine.trim();
											if (condOpenRe.match(tr))
											{
												var opensBlock:Bool = isHxFile
													? (tr.indexOf('{') >= 0 && tr.indexOf('}') < 0)
													: (!condEndsSameLineRe.match(tr));
												if (opensBlock)
												{
													condDepth++;
													continue;
												}
											}
											if (assignLineRe.match(tr))
											{
												var vStr = assignLineRe.matched(1).trim().toLowerCase();
												if (vStr.length > 0 && vStr.length <= 48)
												{
													if (condDepth == 0)
													{
														lastUncond = vStr;
														condVals = [];
														condSeen = new Map();
													}
													else if (!condSeen.exists(vStr))
													{
														condSeen.set(vStr, true);
														condVals.push(vStr);
													}
												}
											}
											if (tr == '}' || tr == 'end')
											{
												if (condDepth > 0) condDepth--;
											}
										}
										if (condVals.length > 0)
										{
											for (cv in condVals)
											{
												if (!valSeen.exists(cv)) { valSeen.set(cv, true); vals.push(cv); }
											}
											if (lastUncond != null && !valSeen.exists(lastUncond))
											{
												valSeen.set(lastUncond, true);
												vals.push(lastUncond);
											}
										}
										else if (lastUncond != null)
										{
											valSeen.set(lastUncond, true);
											vals.push(lastUncond);
										}

										if (vals.length == 0)
										{
											// also support function-returned strings, scanning only the called function's body
											// (instead of every return '...' across the whole file)
											var fnCallRe = new EReg('\\b' + rhsVar + '(?:\\s*:\\s*String)?\\s*=\\s*([A-Za-z_][A-Za-z0-9_]*)\\s*\\(', '');
											if (fnCallRe.match(scanTxt))
											{
												var calledFn = fnCallRe.matched(1);
												var fnDefRe = new EReg('\\bfunction\\s+' + calledFn + '\\s*\\([^\\)]*\\)', '');
												var searchSrc = scanTxt;
												if (fnDefRe.match(scanTxt))
												{
													var fmp = fnDefRe.matchedPos();
													var bodyStart = fmp.pos + fmp.len;
													if (isHxFile)
													{
														var ob = scanTxt.indexOf('{', bodyStart);
														if (ob >= 0)
														{
															var d = 1;
															var ci = ob + 1;
															var inQ = 0;
															while (ci < scanTxt.length && d > 0)
															{
																var ch = scanTxt.fastCodeAt(ci);
																if (inQ != 0)
																{
																	if (ch == 92) ci++;
																	else if (ch == inQ) inQ = 0;
																}
																else
																{
																	if (ch == 39 || ch == 34) inQ = ch;
																	else if (ch == 123) d++;
																	else if (ch == 125) d--;
																}
																ci++;
															}
															searchSrc = scanTxt.substr(ob, ci - ob);
														}
													}
													else
													{
														var endIdx = scanTxt.indexOf('\nfunction ', bodyStart);
														searchSrc = (endIdx > bodyStart) ? scanTxt.substr(bodyStart, endIdx - bodyStart) : scanTxt.substr(bodyStart);
													}
												}
												var retRe = ~/\breturn\s+['"]([^'"]+)['"]/g;
												var rp = 0;
												while (retRe.matchSub(searchSrc, rp))
												{
													var rv = retRe.matched(1).trim().toLowerCase();
													if (rv.length > 0 && rv.length <= 48 && !valSeen.exists(rv))
													{
														valSeen.set(rv, true);
														vals.push(rv);
													}
													var rmp = retRe.matchedPos();
													var __next = rmp.pos + rmp.len; rp = (__next > rp) ? __next : (rp + 1);
												}
											}
										}
										if (vals.length > 0 && vals.length <= 16)
											resolvedSubVals = vals;
									}
								}

								// prevent unscoped random loading screens (e.g. loading/1..58) and icon prefixes
								// from exploding lite song syncs, while never capping explicitly resolved song loading art
								var isLoadingFanout:Bool = (imgPref.startsWith('images/loading/') && resolvedSubVals == null);
								var isIconFanout:Bool = (imgPref.startsWith('images/icons/'));
								var loadingAdded = 0;
								for (r in allFiles)
								{
									var rl = r.toLowerCase();
									if (rl.startsWith(imgPref) || rl.startsWith(sndPref) || rl.startsWith(vidPref))
									{
										if (resolvedSubVals != null)
										{
											var subRest:String = rl.startsWith(imgPref) ? rl.substr(imgPref.length) : (rl.startsWith(sndPref) ? rl.substr(sndPref.length) : rl.substr(vidPref.length));
											var subMatched = false;
											for (sv in resolvedSubVals)
											{
												if (subRest.startsWith(sv + '/') || subRest.startsWith(sv + '.') || subRest.startsWith(sv + '-') || subRest == sv)
												{
													subMatched = true;
													break;
												}
											}
											if (!subMatched) continue;
										}
										if (isLoadingFanout && rl.endsWith('.png'))
										{
											// always keep tiny UI bars/text; cap huge random loading wallpapers to 2
											if (rl.indexOf('/extra/') < 0 && loadingAdded >= 2) continue;
											if (rl.indexOf('/extra/') < 0) loadingAdded++;
										}
										else if (isIconFanout)
										{
											var keepIcon = (rl.indexOf('bf') >= 0 || rl.indexOf('dad') >= 0 || rl.indexOf('face') >= 0);
											if (!keepIcon)
											{
												for (chKey in charsSeen.keys())
												{
													if (chKey.length > 0 && rl.indexOf(chKey) >= 0) { keepIcon = true; break; }
												}
											}
											if (!keepIcon) continue;
										}
										addRel(r);
									}
								}
							}
						}
						var mp = dynPrefixRe.matchedPos();
						var __next = mp.pos + mp.len; p = (__next > p) ? __next : (p + 1);
					}

					// dynamic middle-variable path concatenations
					p = 0;
					while (dynMidRe.matchSub(scanTxt, p))
					{
						var pref = dynMidRe.matched(1).trim().replace('\\', '/').toLowerCase();
						var suf = dynMidRe.matched(2).trim().replace('\\', '/').toLowerCase();
						while (pref.startsWith('/')) pref = pref.substr(1);
						if (pref.length >= 2 && suf.length >= 2)
						{
							var imgPref = pref.startsWith('images/') ? pref : ('images/' + pref);
							var sndPref = pref.startsWith('sounds/') ? pref : ('sounds/' + pref);
							var vidPref = pref.startsWith('videos/') ? pref : ('videos/' + pref);
							for (r in allFiles)
							{
								var rl = r.toLowerCase();
								if (rl.startsWith(imgPref) || rl.startsWith(sndPref) || rl.startsWith(vidPref))
								{
									var dotIdx = rl.lastIndexOf('.');
									var noExt = dotIdx > 0 ? rl.substr(0, dotIdx) : rl;
									if (noExt.endsWith(suf) || rl.endsWith(suf))
										addRel(r);
								}
							}
						}
						var mp = dynMidRe.matchedPos();
						var __next = mp.pos + mp.len; p = (__next > p) ? __next : (p + 1);
					}

					// single/multi-folder dynamic media concatenations (e.g. makeLuaSprite(..., 'creditos/'..image))
					p = 0;
					while (mediaDynPrefRe.matchSub(scanTxt, p))
					{
						var mPref = mediaDynPrefRe.matched(1).trim().replace('\\', '/');
						while (mPref.startsWith('/')) mPref = mPref.substr(1);
						var mLow = mPref.toLowerCase();
						if (mLow.length >= 2 && !mediaDynPrefSeen.exists(mLow))
						{
							mediaDynPrefSeen.set(mLow, true);
							mediaDynPrefixes.push(mPref);
						}
						var mp = mediaDynPrefRe.matchedPos();
						var __next = mp.pos + mp.len; p = (__next > p) ? __next : (p + 1);
					}

					// numeric random media ranges: e.g. 'loading/'..math.random(1,58), 'loading/extra/proTip/'..getRandomInt(1,11)
					var mediaDynRangeRe = ~/["']([A-Za-z0-9_.\-\/]+\/)["']\s*(?:\.\.|\+)\s*(?:math\.random|getRandomInt|FlxG\.random\.int)\s*\(\s*(\d+)\s*,\s*(\d+)\s*\)/g;
					p = 0;
					while (mediaDynRangeRe.matchSub(scanTxt, p))
					{
						var rPref = mediaDynRangeRe.matched(1).trim().replace('\\', '/');
						while (rPref.startsWith('/')) rPref = rPref.substr(1);
						var rLo:Null<Int> = Std.parseInt(mediaDynRangeRe.matched(2));
						var rHi:Null<Int> = Std.parseInt(mediaDynRangeRe.matched(3));
						if (rPref.length >= 2 && rLo != null && rHi != null && rHi >= rLo && (rHi - rLo) <= 128)
						{
							for (idx in rLo...(rHi + 1))
							{
								addImageRef(rPref + idx);
								var rLow = rPref.toLowerCase();
								if (rLow.startsWith('sounds/'))
								{
									addRel(rPref + idx + '.ogg');
									addRel(rPref + idx + '.wav');
								}
								else
								{
									addRel('sounds/' + rPref + idx + '.ogg');
									addRel('sounds/' + rPref + idx + '.wav');
								}
							}
						}
						var mp = mediaDynRangeRe.matchedPos();
						var __next = mp.pos + mp.len; p = (__next > p) ? __next : (p + 1);
					}

					// local folder-prefix variables (e.g. local locate = 'stages/shobon worlds/' used as Locate..'w1-1')
					var varDirPrefRe = ~/\b(?:local\s+)?[A-Za-z0-9_]+\s*=\s*["']([A-Za-z0-9_.\-\/ ]+\/)["']/g;
					p = 0;
					while (varDirPrefRe.matchSub(scanTxt, p))
					{
						var vPref = varDirPrefRe.matched(1).trim().replace('\\', '/');
						while (vPref.startsWith('/')) vPref = vPref.substr(1);
						var vLow = vPref.toLowerCase();
						if (vLow.length >= 2 && !mediaDynPrefSeen.exists(vLow))
						{
							mediaDynPrefSeen.set(vLow, true);
							mediaDynPrefixes.push(vPref);
						}
						var mp = varDirPrefRe.matchedPos();
						var __next = mp.pos + mp.len; p = (__next > p) ? __next : (p + 1);
					}

					// explicit video playback calls + auto-detected script-local wrapper functions whose body calls a video API
					// handles bare video names containing parentheses/spaces and arbitrary wrapper names without hardcoding
					var videoApiDetectRe = ~/(?:startVideo|playVideo|Paths\.videos?|FlxVideoSprite|FlxVideo|VideoSprite|VideoHandler|makeVideo\w*|loadVideo\w*|cutsceneVideo)/i;
					var videoWrapperNames:Array<String> = [];
					var videoWrapperSeen:Map<String, Bool> = new Map();
					if (videoApiDetectRe.match(scanTxt))
					{
						anyScriptUsesVideoApi = true;
						var fnHeadRe = ~/\bfunction\s+([A-Za-z_][A-Za-z0-9_]*)\s*\([^\)]*\)/g;
						var fp = 0;
						while (fnHeadRe.matchSub(scanTxt, fp))
						{
							var fName = fnHeadRe.matched(1);
							var fmp = fnHeadRe.matchedPos();
							var bStart = fmp.pos + fmp.len;
							var bodyStr = '';
							if (isHxFile)
							{
								var ob = scanTxt.indexOf('{', bStart);
								if (ob >= 0 && ob - bStart < 64)
								{
									var d = 1;
									var ci = ob + 1;
									var inQ = 0;
									while (ci < scanTxt.length && d > 0)
									{
										var ch = scanTxt.fastCodeAt(ci);
										if (inQ != 0)
										{
											if (ch == 92) ci++;
											else if (ch == inQ) inQ = 0;
										}
										else
										{
											if (ch == 39 || ch == 34) inQ = ch;
											else if (ch == 123) d++;
											else if (ch == 125) d--;
										}
										ci++;
									}
									bodyStr = scanTxt.substr(ob, ci - ob);
								}
							}
							else
							{
								var nextFn = scanTxt.indexOf('\nfunction ', bStart);
								var nextLocFn = scanTxt.indexOf('\nlocal function ', bStart);
								var bEnd = scanTxt.length;
								if (nextFn > bStart && nextFn < bEnd) bEnd = nextFn;
								if (nextLocFn > bStart && nextLocFn < bEnd) bEnd = nextLocFn;
								bodyStr = scanTxt.substr(bStart, bEnd - bStart);
							}
							if (bodyStr.length > 0 && videoApiDetectRe.match(bodyStr))
							{
								var fLow = fName.toLowerCase();
								if (fLow != 'oncreate' && fLow != 'oncreatepost' && fLow != 'onupdate' && fLow != 'onupdatepost'
									&& fLow != 'onbeathit' && fLow != 'onstephit' && fLow != 'onevent' && fLow != 'onstartcountdown'
									&& fLow != 'onendsong' && !videoWrapperSeen.exists(fLow))
								{
									videoWrapperSeen.set(fLow, true);
									videoWrapperNames.push(fName);
								}
							}
							fp = bStart;
						}
					}
					var baseVidPattern = '(?:startVideo|playVideo|Paths\\.videos?|FlxVideoSprite|FlxVideo|VideoSprite|VideoHandler|makeVideo\\w*|loadVideo\\w*|cutsceneVideo';
					for (wn in videoWrapperNames)
						baseVidPattern += '|' + wn;
					baseVidPattern += ')\\s*\\(';
					var videoCallHeadRe = new EReg(baseVidPattern, 'gi');
					p = 0;
					while (videoCallHeadRe.matchSub(scanTxt, p))
					{
						var mp = videoCallHeadRe.matchedPos();
						var argStart:Int = mp.pos + mp.len;
						var cur:Int = argStart;
						var depth = 1;
						var inQ = 0;
						var scanLim = Std.int(Math.min(scanTxt.length, argStart + 512));
						while (cur < scanLim && depth > 0)
						{
							var ch:Int = scanTxt.fastCodeAt(cur);
							if (inQ != 0)
							{
								if (ch == 92) cur++; // backslash escape
								else if (ch == inQ) inQ = 0;
							}
							else
							{
								if (ch == 39 || ch == 34) inQ = ch;
								else if (ch == 40) depth++; // '('
								else if (ch == 41) depth--; // ')'
								else if (ch == 10 || ch == 13) break;
							}
							cur++;
						}
						var argEnd:Int = (depth == 0) ? (cur - 1) : cur;
						if (argEnd > argStart)
						{
							var argsChunk = scanTxt.substr(argStart, argEnd - argStart);
							for (vTok in extractQuotedStrings(argsChunk))
							{
								if (vTok != null && vTok.trim().length > 0)
									addMediaRef(vTok, true);
							}
						}
						p = argEnd > mp.pos ? argEnd : (mp.pos + mp.len);
					}

					// exact asset references
					var usesDynamicCharApi:Bool = (
						scanTxt.indexOf('addCharacterToList') >= 0
						|| scanTxt.indexOf('objects.Character') >= 0
						|| scanTxt.indexOf('objects.Boyfriend') >= 0
						|| scanTxt.indexOf('Change Character') >= 0
					);
					for (tok in extractQuotedStrings(scanTxt))
					{
						addMediaRef(tok);
						if (tok != null && tok.length >= 2 && tok.indexOf('\n') < 0 && tok.indexOf('/') < 0)
						{
							for (part in tok.split(','))
							{
								var cleanTok = part.trim();
								var cleanLow = cleanTok.toLowerCase();
								if (cleanTok.length >= 2 && cleanTok.length <= 64 && !scriptQuotedSeen.exists(cleanLow))
								{
									scriptQuotedSeen.set(cleanLow, true);
									scriptQuotedTokens.push(cleanTok);
								}
								// Resolve Lua table/variable character names passed to addCharacterToList / createInstance
								if (usesDynamicCharApi && cleanTok.length >= 1 && cleanTok.length <= 64
									&& (lowerMap.exists('characters/$cleanLow.json') || lowerMap.exists('data/characters/$cleanLow.json')))
								{
									addChar(cleanTok);
								}
							}
						}
					}
				}
				catch (e:Dynamic) { backend.DebugTrace.code('OMS:ERR', scEntry.rel + ' err=' + Std.string(e)); }
			}
		}

		// when an active song/event script invokes a dynamic video API (e.g. Uli Event.lua
		// or playVideo.lua -> startVideo(value1)), resolve all chart event argument tokens against videos/<arg>.mp4/.webm
		if (anyScriptUsesVideoApi && eventArgTokens.length > 0)
		{
			for (evTok in eventArgTokens)
				addMediaRef(evTok, true);
		}

		if (mediaDynPrefixes.length > 0)
		{
			var dynTokens:Array<String> = [];
			var dynTokSeen:Map<String, Bool> = new Map();
			inline function pushDynTok(t:String)
			{
				if (t == null) return;
				var clean = t.trim();
				if (clean.length < 2) return;
				var tl = clean.toLowerCase();
				if (!dynTokSeen.exists(tl))
				{
					dynTokSeen.set(tl, true);
					dynTokens.push(clean);
				}
			}
			for (t in eventArgTokens) pushDynTok(t);
			for (t in scriptQuotedTokens) pushDynTok(t);
			for (k in charsSeen.keys()) pushDynTok(k);
			for (k in stagesSeen.keys()) pushDynTok(k);
			for (k in activeSongs.keys()) pushDynTok(k);

			for (pref in mediaDynPrefixes)
			{
				var prefLow = pref.toLowerCase();
				for (tok in dynTokens)
				{
					var cand = pref + tok;
					addImageRef(cand);
					if (prefLow.startsWith('sounds/'))
					{
						addRel('$cand.ogg');
						addRel('$cand.wav');
					}
					else if (prefLow.startsWith('music/'))
					{
						addRel('$cand.ogg');
					}
					else
					{
						addRel('sounds/$cand.ogg');
						addRel('sounds/$cand.wav');
					}
				}
			}
		}

		if (isPixelStageSong)
			addDir('images/pixelui');

		// (skipping unused Inst-<otherDiff>.ogg / Voices-<otherDiff>.ogg variants from other difficulties)
		for (ac in songAudioCandidates)
		{
			var rel = ac.rel;
			var slash = rel.lastIndexOf('/');
			var fn = (slash >= 0 ? rel.substr(slash + 1) : rel).toLowerCase();
			var dot = fn.lastIndexOf('.');
			var stem = dot > 0 ? fn.substr(0, dot) : fn;
			var skipAudio = false;
			var dashPos = stem.indexOf('-');
			if (dashPos > 0)
			{
				var head = stem.substr(0, dashPos);
				var tail = stem.substr(dashPos + 1);
				if (head == 'inst' || head == 'voices')
				{
					var matchesActive = activeDiffs.exists(tail) || (isErectDiff && (tail == 'erect' || tail == 'nightmare')) || referencedAudioSuffixes.exists(tail);
					var matchesOtherDiff = otherDiffSuffixes.exists(tail) || (!isErectDiff && (tail == 'erect' || tail == 'nightmare'));
					if (matchesOtherDiff && !matchesActive)
						skipAudio = true;
				}
			}
			if (!skipAudio)
				addRel(rel);
		}

		// auto-include custom Psych countdown sounds (sounds/intro3*, intro2*, intro1*, introGo*)
		// narrowed to active literal introSoundsSuffix values when known so unused countdown sets stay excluded
		var useFilteredIntros = (!hasDynamicIntroSuffix && Lambda.count(literalIntroSuffixes) > 0);
		for (r in allFiles)
		{
			var rl = r.toLowerCase();
			if (rl.startsWith('sounds/') && (rl.endsWith('.ogg') || rl.endsWith('.wav')))
			{
				var fn = rl.substr(7);
				if (fn.indexOf('/') >= 0) continue;
				var dot = fn.lastIndexOf('.');
				var stem = dot > 0 ? fn.substr(0, dot) : fn;
				var matchedBase:String = null;
				for (b in ['intro3', 'intro2', 'intro1', 'introgo'])
				{
					if (stem.startsWith(b)) { matchedBase = b; break; }
				}
				if (matchedBase == null) continue;
				if (!useFilteredIntros)
				{
					addRel(r);
				}
				else
				{
					var sfx = stem.substr(matchedBase.length);
					if (sfx.length == 0 || literalIntroSuffixes.exists(sfx))
						addRel(r);
				}
			}
		}

		var out:Array<String> = [];
		for (k in selected.keys()) out.push(k);
		out.sort(Reflect.compare);
		return out;
	}

	public static function buildBaseSongManifestAsync(songPath:String, weekName:String, onDone:Array<ModManifestEntry>->Int->Void, ?diff:String = '', ?voiceTrack:String = '', ?overlayMod:String = '')
	{
		var songSlug:String = songPath != null ? backend.Paths.formatToSongPath(songPath) : '';
		var cleanWeek:String = weekName != null ? weekName.trim() : '';
		var cleanDiff:String = diff != null ? diff.trim() : '';
		var cleanVt:String = voiceTrack != null ? voiceTrack.trim().toLowerCase() : '';
		var safeOverlayMod:String = (overlayMod != null && overlayMod.trim().length > 0) ? sanitizeModFolder(overlayMod) : '';
		var roomSkins:Array<String> = collectRoomSkinsSnapshot();

		var embeddedIds:Array<String> = [];
		var embeddedSeen:Map<String, Bool> = new Map();
		var allAssetIds:Array<String> = [];
		var baseCharIds:Map<String, String> = new Map();
		var baseStageIds:Map<String, String> = new Map();
		var extraLibPrefixes:Map<String, Bool> = new Map();
		var baseImgPrefixes:Array<String> = [];
		var baseIcons:Map<String, Bool> = new Map();
		var cleanWeekLow = cleanWeek.toLowerCase();
		try
		{
			var dataPrefix = 'assets/shared/data/$songSlug/';
			var songsPrefix = 'assets/songs/$songSlug/';
			var weekAsset = cleanWeek.length > 0 ? 'assets/shared/weeks/$cleanWeek.json' : '';
			var weekLibPrefix = cleanWeekLow.length > 0 ? 'assets/$cleanWeekLow/' : '';
			for (id in openfl.utils.Assets.list())
			{
				if (id == null) continue;
				allAssetIds.push(id);
				var idLow = id.toLowerCase();
				if (id.startsWith('assets/shared/characters/') && idLow.endsWith('.json'))
				{
					var ck = id.substr('assets/shared/characters/'.length, id.length - 'assets/shared/characters/'.length - 5).toLowerCase();
					baseCharIds.set(ck, id);
				}
				else if (id.startsWith('assets/shared/stages/') && idLow.endsWith('.json'))
				{
					var sk = id.substr('assets/shared/stages/'.length, id.length - 'assets/shared/stages/'.length - 5).toLowerCase();
					baseStageIds.set(sk, id);
				}
				if (id.startsWith(dataPrefix) || id.startsWith(songsPrefix) || (weekAsset.length > 0 && id == weekAsset)
					|| (weekLibPrefix.length > 0 && idLow.startsWith(weekLibPrefix)))
				{
					if (!embeddedSeen.exists(id)) { embeddedSeen.set(id, true); embeddedIds.push(id); }
				}
			}

			// discover characters, stages, sprite prefixes, icons, and any dedicated assets/<library>/ dynamically from the song's chart JSONs
			var baseChars:Map<String, Bool> = new Map();
			var baseStages:Map<String, Bool> = new Map();
			function parseChartRawForBase(raw:String)
			{
				if (raw == null || raw.length == 0) return;
				try
				{
					var parsed:Dynamic = parseLooseJson(raw);
					if (parsed == null) return;
					var so:Dynamic = (parsed.song != null && !Std.isOfType(parsed.song, String)) ? parsed.song : parsed;
					for (cf in [so.player1, so.player2, so.gfVersion, so.player3])
						if (cf != null && Std.string(cf).trim().length > 0) baseChars.set(Std.string(cf).trim().toLowerCase(), true);
					if (so.stage != null && Std.string(so.stage).trim().length > 0)
						baseStages.set(Std.string(so.stage).trim().toLowerCase(), true);
					var evArr:Dynamic = so.events != null ? so.events : parsed.events;
					if (Std.isOfType(evArr, Array))
					{
						for (eg in (cast evArr : Array<Dynamic>))
						{
							if (Std.isOfType(eg, Array) && (cast eg : Array<Dynamic>).length >= 2 && Std.isOfType(eg[1], Array))
							{
								for (sub in (cast eg[1] : Array<Dynamic>))
								{
									if (Std.isOfType(sub, Array) && (cast sub : Array<Dynamic>).length >= 3)
									{
										if (Std.string(sub[0]).trim().toLowerCase() == 'change character')
										{
											var cn = Std.string(sub[2]).trim().toLowerCase();
											if (cn.length > 0) baseChars.set(cn, true);
										}
									}
								}
							}
						}
					}
				}
				catch (_:Dynamic) {}
			}
			for (id in embeddedIds)
			{
				if (id.startsWith(dataPrefix) && id.toLowerCase().endsWith('.json'))
				{
					try { parseChartRawForBase(openfl.utils.Assets.getText(id)); } catch (_:Dynamic) {}
				}
			}
			for (cKey in baseChars.keys())
			{
				var cId = baseCharIds.get(cKey);
				if (cId != null)
				{
					if (!embeddedSeen.exists(cId)) { embeddedSeen.set(cId, true); embeddedIds.push(cId); }
					try
					{
						var co:Dynamic = parseLooseJson(openfl.utils.Assets.getText(cId));
						if (co != null)
						{
							if (co.image != null)
							{
								for (part in Std.string(co.image).split(','))
								{
									var pp = part.trim().replace('\\', '/').toLowerCase();
									while (pp.startsWith('/')) pp = pp.substr(1);
									if (pp.startsWith('images/')) pp = pp.substr(7);
									if (pp.length > 0)
									{
										if (!baseImgPrefixes.contains(pp)) baseImgPrefixes.push(pp);
										var sl = pp.indexOf('/');
										if (sl > 0)
										{
											var topLib = pp.substr(0, sl);
											if (!TOP_ASSET_DIRS.contains(topLib))
												extraLibPrefixes.set('assets/$topLib/', true);
										}
									}
								}
							}
							if (co.healthicon != null)
							{
								var ic = Std.string(co.healthicon).trim().toLowerCase();
								if (ic.length > 0) baseIcons.set(ic, true);
							}
						}
					}
					catch (_:Dynamic) {}
				}
			}
			for (stKey in baseStages.keys())
			{
				if (stKey.length > 0 && !TOP_ASSET_DIRS.contains(stKey)) extraLibPrefixes.set('assets/$stKey/', true);
				var stId = baseStageIds.get(stKey);
				if (stId != null)
				{
					if (!embeddedSeen.exists(stId)) { embeddedSeen.set(stId, true); embeddedIds.push(stId); }
					try
					{
						var so:Dynamic = parseLooseJson(openfl.utils.Assets.getText(stId));
						if (so != null && Std.isOfType(so.objects, Array))
						{
							for (o in (cast so.objects : Array<Dynamic>))
							{
								if (o != null && o.image != null)
								{
									var pp = Std.string(o.image).trim().replace('\\', '/').toLowerCase();
									while (pp.startsWith('/')) pp = pp.substr(1);
									if (pp.startsWith('images/')) pp = pp.substr(7);
									if (pp.length > 0 && !baseImgPrefixes.contains(pp)) baseImgPrefixes.push(pp);
								}
							}
						}
					}
					catch (_:Dynamic) {}
				}
			}
			for (id in allAssetIds)
			{
				if (embeddedSeen.exists(id)) continue;
				var idLow = id.toLowerCase();
				var matched = false;
				for (lp in extraLibPrefixes.keys())
				{
					if (idLow.startsWith(lp)) { matched = true; break; }
				}
				if (!matched && idLow.startsWith('assets/shared/images/'))
				{
					var imgSub = idLow.substr('assets/shared/images/'.length);
					for (pref in baseImgPrefixes)
					{
						var pNoExt = (pref.endsWith('.png') || pref.endsWith('.xml') || pref.endsWith('.txt')) ? pref.substr(0, pref.length - 4) : pref;
						if (imgSub == pNoExt + '.png' || imgSub == pNoExt + '.xml' || imgSub == pNoExt + '.txt'
							|| imgSub == pNoExt + '.json' || imgSub.startsWith(pNoExt + '/'))
						{
							matched = true;
							break;
						}
					}
				}
				if (!matched && idLow.startsWith('assets/shared/images/icons/icon-'))
				{
					var icFn = idLow.substr('assets/shared/images/icons/icon-'.length);
					var dot = icFn.lastIndexOf('.');
					var icKey = dot > 0 ? icFn.substr(0, dot) : icFn;
					if (baseIcons.exists(icKey)) matched = true;
				}
				if (matched)
				{
					embeddedSeen.set(id, true);
					embeddedIds.push(id);
				}
			}
		}
		catch (_:Dynamic) {}

		// fatal native SDL/JNI crash when FULL Android hosts stream base-game / erect / nightmare songs
		var stagedEmbedded:Map<String, String> = #if mobile stageEmbeddedAssetsOnMain(embeddedIds); #else new Map(); #end

		Thread.create(function()
		{
			var list:Array<ModManifestEntry> = [];
			var seen:Map<String, Bool> = new Map();
			var srcMap:Map<String, {isAsset:Bool, src:String}> = new Map();
			var totalBytes = 0;

			try
			{
				function addDiskFile(absPath:String, relPath:String)
				{
					if (seen.exists(relPath) || !isSafeRelativePath(relPath)) return;
					if (!FileSystem.exists(absPath) || FileSystem.isDirectory(absPath)) return;
					try
					{
						var st = FileSystem.stat(absPath);
						var crc = computeFileCrc(absPath);
						seen.set(relPath, true);
						srcMap.set(relPath, {isAsset: false, src: absPath});
						list.push({p: relPath, s: st.size, c: crc});
						totalBytes += st.size;
					}
					catch (_:Dynamic) {}
				}

				function scanDiskDir(absDir:String, relPrefix:String)
				{
					if (!FileSystem.exists(absDir) || !FileSystem.isDirectory(absDir)) return;
					var items:Array<String> = [];
					try { items = FileSystem.readDirectory(absDir); } catch (_:Dynamic) { return; }
					items.sort(Reflect.compare);
					for (it in items)
					{
						if (it == null || it.length == 0 || it.startsWith('.')) continue;
						var full = absDir + '/' + it;
						var rel = relPrefix + '/' + it;
						if (FileSystem.isDirectory(full)) scanDiskDir(full, rel);
						else addDiskFile(full, rel);
					}
				}

				// if this base-game song uses a V-Slice character/voice-track overlay mod (e.g. sky mix on 2Hot)
				// include its minimal song/mix files first so guests without that overlay mod download and play the exact mix
				if (safeOverlayMod.length > 0 && songSlug.length > 0)
				{
					var overlayRoot:String = resolveHostSourceRoot(safeOverlayMod);
					if (FileSystem.exists(overlayRoot) && FileSystem.isDirectory(overlayRoot))
					{
						var allOverlayRel:Array<String> = [];
						listAllSafeFiles(overlayRoot, '', allOverlayRel);
						var chosenOverlay:Array<String> = collectVSliceLiteRelPaths(overlayRoot, allOverlayRel, songSlug, cleanDiff, cleanVt);
						for (rel in chosenOverlay)
							addDiskFile(overlayRoot + '/' + rel, rel);
					}
				}

				if (songSlug.length > 0)
				{
					scanDiskDir('assets/shared/data/$songSlug', 'data/$songSlug');
					scanDiskDir('assets/songs/$songSlug', 'songs/$songSlug');
					if (cleanWeek.length > 0) addDiskFile('assets/shared/weeks/$cleanWeek.json', 'weeks/$cleanWeek.json');

					var baseModRoot = mobile.StorageUtil.getModsDirectory() + BASE_ONLINE_MOD_FOLDER;
					scanDiskDir('$baseModRoot/data/$songSlug', 'data/$songSlug');
					scanDiskDir('$baseModRoot/songs/$songSlug', 'songs/$songSlug');
					if (cleanWeek.length > 0) addDiskFile('$baseModRoot/weeks/$cleanWeek.json', 'weeks/$cleanWeek.json');

					if (cleanWeekLow.length > 0 && FileSystem.exists('assets/$cleanWeekLow'))
					{
						scanDiskDir('assets/$cleanWeekLow/images', 'images');
						scanDiskDir('assets/$cleanWeekLow/sounds', 'sounds');
					}
					for (lp in extraLibPrefixes.keys())
					{
						var libPath = lp.substr(0, lp.length - 1);
						if (FileSystem.exists(libPath))
						{
							scanDiskDir('$libPath/images', 'images');
							scanDiskDir('$libPath/sounds', 'sounds');
						}
					}
				}

				for (rel => stagedPath in stagedEmbedded)
				{
					addDiskFile(stagedPath, rel);
				}
				#if !mobile
				var missingEmbedded:Array<String> = [];
				for (id in embeddedIds)
				{
					if (id == null || id.length == 0) continue;
					var rel:String = stripEmbeddedAssetPrefix(id);
					if (rel.length > 0 && !seen.exists(rel))
					{
						if (FileSystem.exists(id) && !FileSystem.isDirectory(id))
							addDiskFile(id, rel);
						else
							missingEmbedded.push(id);
					}
				}
				if (missingEmbedded.length > 0)
				{
					for (rel => stagedPath in stageEmbeddedAssetsOnMain(missingEmbedded))
						addDiskFile(stagedPath, rel);
				}
				#end

				for (sk in roomSkins)
				{
					for (sf in OnlineCharPreviewUtil.collectSkinTransferFiles(sk, BASE_ONLINE_MOD_FOLDER))
						addDiskFile(sf.abs, sf.rel);
				}
			}
			catch (e:Dynamic)
			{
				trace('[OnlineModSync] buildBaseSongManifestAsync worker error: $e');
			}

			OnlineManager.runOnMain(function()
			{
				_hostBaseSources = srcMap;
				if (onDone != null) onDone(list, totalBytes);
			});
		});
	}

	public static function buildManifestAsync(modFolder:String, songPath:String, diff:String, weekName:String, syncMode:String, onDone:Array<ModManifestEntry>->Int->Void)
	{
		// snapshot global mods, room skins, active variation/voiceTrack & embedded base assets on main thread before spawning worker
		var globalMods:Array<String> = #if MODS_ALLOWED backend.Mods.getGlobalMods().copy() #else [] #end;
		var roomSkins:Array<String> = collectRoomSkinsSnapshot();
		var roomVoiceTrack:String = (OnlineManager.room != null) ? OnlineManager.resolveRoomVoiceTrack(OnlineManager.room) : '';
		var normSlugMain:String = songPath != null ? backend.Paths.formatToSongPath(songPath) : '';
		// cache immutable base-game character/stage JSONs & embedded asset IDs ONCE per session
		if (!_baseCacheInit)
		{
			_baseCacheInit = true;
			_cachedBaseAssetIds = [];
			_cachedBaseCharJsons = new Map();
			_cachedBaseStageJsons = new Map();
			try
			{
				var charPref = 'assets/shared/characters/';
				var stagePref = 'assets/shared/stages/';
				for (id in openfl.utils.Assets.list())
				{
					if (id == null) continue;
					_cachedBaseAssetIds.push(id);
					if (id.startsWith(charPref) && id.endsWith('.json'))
					{
						var cKey = id.substr(charPref.length, id.length - charPref.length - 5).toLowerCase();
						try { var t = openfl.utils.Assets.getText(id); if (t != null) _cachedBaseCharJsons.set(cKey, t); } catch (_:Dynamic) {}
					}
					else if (id.startsWith(stagePref) && id.endsWith('.json'))
					{
						var stKey = id.substr(stagePref.length, id.length - stagePref.length - 5).toLowerCase();
						try { var t = openfl.utils.Assets.getText(id); if (t != null) _cachedBaseStageJsons.set(stKey, t); } catch (_:Dynamic) {}
					}
				}
			}
			catch (_:Dynamic) {}
			for (pair in [
				{dir: 'assets/shared/characters', map: _cachedBaseCharJsons},
				{dir: 'assets/shared/stages', map: _cachedBaseStageJsons}
			])
			{
				if (FileSystem.exists(pair.dir) && FileSystem.isDirectory(pair.dir))
				{
					try
					{
						for (f in FileSystem.readDirectory(pair.dir))
						{
							if (!f.toLowerCase().endsWith('.json')) continue;
							var k = f.substr(0, f.length - 5).toLowerCase();
							if (!pair.map.exists(k))
							{
								try { pair.map.set(k, File.getContent(pair.dir + '/' + f)); } catch (_:Dynamic) {}
							}
						}
					}
					catch (_:Dynamic) {}
				}
			}
		}

		var baseCharJsonTexts:Map<String, String> = _cachedBaseCharJsons;
		var baseStageJsonTexts:Map<String, String> = _cachedBaseStageJsons;
		var embeddedBaseIds:Array<String> = [];
		var dPref = 'assets/shared/data/$normSlugMain/';
		var sPref = 'assets/songs/$normSlugMain/';
		for (id in _cachedBaseAssetIds)
		{
			if (id.startsWith(dPref) || id.startsWith(sPref))
				embeddedBaseIds.push(id);
		}

		// stage embedded fallback base assets on the MAIN THREAD before spawning worker thread
		var normDiffMain:String = (diff != null && diff.trim().length > 0) ? backend.Paths.formatToSongPath(diff) : '';
		var isErectDiffMain = (normDiffMain == 'erect' || normDiffMain == 'nightmare');
		var wantedStemMain:String = (normDiffMain.length > 0 && normDiffMain != 'normal')
			? '$normSlugMain-$normDiffMain'
			: normSlugMain;
		var wantedChartMain = 'data/$normSlugMain/$wantedStemMain.json';
		var fallbackRelFilter = function(rel:String):Bool
		{
			var rl = rel.toLowerCase();
			if (rl.startsWith('data/') && rl.endsWith('.json') && rl != wantedChartMain.toLowerCase() && !rl.endsWith('/events.json'))
			{
				var base = rl.substr(rl.lastIndexOf('/') + 1);
				var stem = base.substr(0, base.length - 5);
				if (backend.Paths.formatToSongPath(stem) != wantedStemMain)
					return false;
			}
			if (rl.startsWith('songs/') && !isErectDiffMain && rl.indexOf('-erect.') >= 0)
				return false;
			return true;
		};
		var stagedFallbackBase:Map<String, String> = #if mobile stageEmbeddedAssetsOnMain(embeddedBaseIds, fallbackRelFilter); #else new Map(); #end

		Thread.create(function()
		{
			var list:Array<ModManifestEntry> = [];
			var totalBytes = 0;
			var fallbackMap:Map<String, {isAsset:Bool, src:String}> = new Map();
			var seenLower:Map<String, Bool> = new Map();
			var safeMod = sanitizeModFolder(modFolder);

			try
			{
			if (safeMod.length > 0)
			{
				sanitizeHostOptMirror(safeMod);
				var modsRoot = mobile.StorageUtil.getModsDirectory();
				var rootDir = resolveHostSourceRoot(safeMod);
				if (FileSystem.exists(rootDir) && FileSystem.isDirectory(rootDir))
				{
					var allRel:Array<String> = [];
					listAllSafeFiles(rootDir, '', allRel);

					var chosenRel:Array<String> = (syncMode == 'song' && songPath != null && songPath.trim().length > 0)
						? collectLiteSongRelPaths(rootDir, allRel, songPath, diff, weekName, baseCharJsonTexts, baseStageJsonTexts, roomVoiceTrack)
						: allRel;

					for (rel in chosenRel)
					{
						var abs = rootDir + '/' + rel;
						try
						{
							var st = FileSystem.stat(abs);
							var crc = computeFileCrc(abs);
							seenLower.set(rel.toLowerCase(), true);
							list.push({p: rel, s: st.size, c: crc});
							totalBytes += st.size;
						}
						catch (_:Dynamic) {}
					}

					// hybrid fallback resolution (e.g. mods/juego original + custom difficulty in mods/data/fresh/
					// or global mods or PC base assets/ that Android lite doesn't have) - Psych layout only
					if (normSlugMain.length > 0 && !backend.CNECompact.isCodenameDiskDir(rootDir) && !backend.VSliceModCompat.isVSliceDiskDir(rootDir))
					{
						var normDiff = (diff != null && diff.trim().length > 0) ? backend.Paths.formatToSongPath(diff) : '';
						var isErectDiff = (normDiff == 'erect' || normDiff == 'nightmare');
						var wantedChart = (normDiff.length > 0 && normDiff != 'normal')
							? 'data/$normSlugMain/$normSlugMain-$normDiff.json'
							: 'data/$normSlugMain/$normSlugMain.json';

						var searchRoots:Array<{dir:String, isBaseAssets:Bool}> = [];
						// fair play: never stream global mods or root /mods/scripts into online manifests
						searchRoots.push({dir: 'assets/shared', isBaseAssets: true});
						searchRoots.push({dir: 'assets', isBaseAssets: true});

						function tryAddFallbackDisk(relPath:String):String
						{
							if (!isSafeRelativePath(relPath) || seenLower.exists(relPath.toLowerCase())) return null;
							for (sr in searchRoots)
							{
								var cand = sr.dir + '/' + relPath;
								if (FileSystem.exists(cand) && !FileSystem.isDirectory(cand))
								{
									try
									{
										var st = FileSystem.stat(cand);
										var crc = computeFileCrc(cand);
										seenLower.set(relPath.toLowerCase(), true);
										fallbackMap.set(relPath, {isAsset: false, src: cand});
										list.push({p: relPath, s: st.size, c: crc});
										totalBytes += st.size;
										return cand;
									}
									catch (_:Dynamic) {}
								}
							}
							return null;
						}

						function tryScanFallbackDir(relDir:String, onlyIfMissingPrefix:Bool = false)
						{
							for (sr in searchRoots)
							{
								var absDir = sr.dir + '/' + relDir;
								if (!FileSystem.exists(absDir) || !FileSystem.isDirectory(absDir)) continue;
								var items:Array<String> = [];
								try { items = FileSystem.readDirectory(absDir); } catch (_:Dynamic) { continue; }
								items.sort(Reflect.compare);
								for (it in items)
								{
									if (it == null || it.length == 0 || it.startsWith('.')) continue;
									var full = absDir + '/' + it;
									var rel = relDir + '/' + it;
									if (FileSystem.isDirectory(full)) continue;
									var lowIt = it.toLowerCase();
									if (relDir.startsWith('songs/'))
									{
										var fileIsErect = lowIt.indexOf('-erect.') >= 0;
										if (!isErectDiff && fileIsErect) continue;
									}
									if (relDir.startsWith('data/') && lowIt.endsWith('.json'))
									{
										if (rel.toLowerCase() != wantedChart.toLowerCase() && lowIt != 'events.json' && lowIt.indexOf('dialogue') < 0)
											continue;
									}
									tryAddFallbackDisk(rel);
								}
							}
						}

						// include requested chart JSON, scripts and audio in manifest
						var addedChartAbs = tryAddFallbackDisk(wantedChart);
						if (addedChartAbs == null && !seenLower.exists(wantedChart.toLowerCase()))
							addedChartAbs = tryAddFallbackDisk('data/$normSlugMain/$normSlugMain.json');
						tryScanFallbackDir('data/$normSlugMain');
						tryScanFallbackDir('songs/$normSlugMain');
						tryScanFallbackDir('videos/$normSlugMain');
						tryScanFallbackDir('shaders');
						tryScanFallbackDir('scripts');

						// if chart or audio came from embedded APK/base assets (already staged on main thread -> disk-only)
						for (rel => stagedPath in stagedFallbackBase)
						{
							if (rel.length == 0 || seenLower.exists(rel.toLowerCase()) || !isSafeRelativePath(rel)) continue;
							if (!FileSystem.exists(stagedPath) || FileSystem.isDirectory(stagedPath)) continue;
							try
							{
								var st = FileSystem.stat(stagedPath);
								var crc = computeFileCrc(stagedPath);
								seenLower.set(rel.toLowerCase(), true);
								fallbackMap.set(rel, {isAsset: false, src: stagedPath});
								list.push({p: rel, s: st.size, c: crc});
								totalBytes += st.size;
							}
							catch (_:Dynamic) {}
						}

						// internal chart SONG.song audio/data folder
						var activeChartAbs:String = addedChartAbs;
						if (activeChartAbs == null)
						{
							var directWanted = rootDir + '/' + wantedChart;
							var directBase = rootDir + '/data/$normSlugMain/$normSlugMain.json';
							if (FileSystem.exists(directWanted)) activeChartAbs = directWanted;
							else if (FileSystem.exists(directBase)) activeChartAbs = directBase;
							else
							{
								var rootDataDir = rootDir + '/data';
								var normStemWanted = (normDiff.length > 0 && normDiff != 'normal') ? '$normSlugMain-$normDiff' : normSlugMain;
								if (FileSystem.exists(rootDataDir) && FileSystem.isDirectory(rootDataDir))
								{
									try
									{
										for (sf in FileSystem.readDirectory(rootDataDir))
										{
											if (backend.Paths.formatToSongPath(sf) != normSlugMain) continue;
											var sfDir = '$rootDataDir/$sf';
											if (!FileSystem.isDirectory(sfDir)) continue;
											for (cf in FileSystem.readDirectory(sfDir))
											{
												var cfl = cf.toLowerCase();
												if (!cfl.endsWith('.json') || cfl.indexOf('event') >= 0 || cfl.indexOf('dialogue') >= 0 || cfl.indexOf('metadata') >= 0) continue;
												var cfNorm = backend.Paths.formatToSongPath(cfl.substr(0, cfl.length - 5));
												if (cfNorm == normStemWanted) { activeChartAbs = '$sfDir/$cf'; break; }
												if (activeChartAbs == null && cfNorm == normSlugMain) activeChartAbs = '$sfDir/$cf';
											}
											if (activeChartAbs != null) break;
										}
									}
									catch (_:Dynamic) {}
								}
							}
						}

						function tryAddIconEverywhere(iconName:String)
						{
							if (iconName == null) return;
							var ic = iconName.trim();
							if (ic.length == 0) return;
							var targets = ['images/icons/icon-$ic.png', 'images/icons/$ic.png'];
							for (t in targets)
							{
								if (seenLower.exists(t.toLowerCase())) return;
								var inRoot = rootDir + '/' + t;
								if (FileSystem.exists(inRoot) && !FileSystem.isDirectory(inRoot))
								{
									try
									{
										var st = FileSystem.stat(inRoot);
										var crc = computeFileCrc(inRoot);
										seenLower.set(t.toLowerCase(), true);
										list.push({p: t, s: st.size, c: crc});
										totalBytes += st.size;
										return;
									}
									catch (_:Dynamic) {}
								}
								if (tryAddFallbackDisk(t) != null) return;
							}
							// case-insensitive icon lookup across rootDir and fallback roots
							var wantA = ('icon-' + ic + '.png').toLowerCase();
							var wantB = (ic + '.png').toLowerCase();
							var checkDirs:Array<{dir:String, isRoot:Bool}> = [{dir: rootDir, isRoot: true}];
							for (sr in searchRoots) checkDirs.push({dir: sr.dir, isRoot: false});
							for (cd in checkDirs)
							{
								var icDir = cd.dir + '/images/icons';
								if (!FileSystem.exists(icDir) || !FileSystem.isDirectory(icDir)) continue;
								try
								{
									for (f in FileSystem.readDirectory(icDir))
									{
										var fl = f.toLowerCase();
										if (fl == wantA || fl == wantB)
										{
											var rel = 'images/icons/' + f;
											if (seenLower.exists(rel.toLowerCase())) return;
											var full = icDir + '/' + f;
											var st = FileSystem.stat(full);
											var crc = computeFileCrc(full);
											seenLower.set(rel.toLowerCase(), true);
											if (!cd.isRoot) fallbackMap.set(rel, {isAsset: false, src: full});
											list.push({p: rel, s: st.size, c: crc});
											totalBytes += st.size;
											return;
										}
									}
								}
								catch (_:Dynamic) {}
							}
						}

						function tryAddImageSetFallback(rawImg:String)
						{
							if (rawImg == null) return;
							var p = rawImg.trim().replace('\\', '/');
							while (p.startsWith('/')) p = p.substr(1);
							if (p.toLowerCase().startsWith('images/')) p = p.substr(7);
							var low = p.toLowerCase();
							if (low.endsWith('.png') || low.endsWith('.xml') || low.endsWith('.txt')) p = p.substr(0, p.length - 4);
							if (p.length == 0) return;
							tryAddFallbackDisk('images/$p.png');
							tryAddFallbackDisk('images/$p.xml');
							tryAddFallbackDisk('images/$p.txt');
							tryAddFallbackDisk('images/$p.json');
							// also check TextureAtlas folder if images/$p/Animation.json exists
							if (tryAddFallbackDisk('images/$p/Animation.json') != null)
								tryScanFallbackDir('images/$p');
						}

						if (activeChartAbs != null && FileSystem.exists(activeChartAbs))
						{
							try
							{
								var rawTxt = CoolUtil.stripBom(File.getContent(activeChartAbs));
								var parsed:Dynamic = Json.parse(rawTxt);
								var songObj:Dynamic = (parsed != null && parsed.song != null && !Std.isOfType(parsed.song, String)) ? parsed.song : parsed;
								if (songObj != null)
								{
									// if the chart's internal SONG.song differs from the folder name
									// also include songs/<chartSongSlug>/* and data/<chartSongSlug>/* from both rootDir & fallback roots
									if (songObj.song != null && Std.isOfType(songObj.song, String))
									{
										var chartSlug = backend.Paths.formatToSongPath(Std.string(songObj.song));
										if (chartSlug.length > 0 && chartSlug != normSlugMain)
										{
											for (subDir in ['songs/$chartSlug', 'data/$chartSlug'])
											{
												var absSub = rootDir + '/' + subDir;
												if (FileSystem.exists(absSub) && FileSystem.isDirectory(absSub))
												{
													try
													{
														for (it in FileSystem.readDirectory(absSub))
														{
															var rel = subDir + '/' + it;
															var full = absSub + '/' + it;
															if (FileSystem.isDirectory(full) || seenLower.exists(rel.toLowerCase())) continue;
															var st = FileSystem.stat(full);
															var crc = computeFileCrc(full);
															seenLower.set(rel.toLowerCase(), true);
															list.push({p: rel, s: st.size, c: crc});
															totalBytes += st.size;
														}
													}
													catch (_:Dynamic) {}
												}
											}
											// then fallback roots (mods/ root, global mods, assets)
											tryScanFallbackDir('songs/$chartSlug');
											tryScanFallbackDir('data/$chartSlug');
										}
									}

									var charNames:Array<String> = [];
									for (chField in [songObj.player1, songObj.player2, songObj.gfVersion, songObj.player3])
									{
										if (chField == null) continue;
										var cn = Std.string(chField).trim();
										if (cn.length > 0 && !charNames.contains(cn)) charNames.push(cn);
									}
									// also inspect change Character events in chart
									var evArr:Dynamic = songObj.events != null ? songObj.events : parsed.events;
									if (Std.isOfType(evArr, Array))
									{
										for (eg in (cast evArr : Array<Dynamic>))
										{
											if (Std.isOfType(eg, Array) && (cast eg : Array<Dynamic>).length >= 2 && Std.isOfType(eg[1], Array))
											{
												for (sub in (cast eg[1] : Array<Dynamic>))
												{
													if (Std.isOfType(sub, Array) && (cast sub : Array<Dynamic>).length >= 3)
													{
														if (Std.string(sub[0]).trim().toLowerCase() == 'change character')
														{
															var cn = Std.string(sub[2]).trim();
															if (cn.length > 0 && !charNames.contains(cn)) charNames.push(cn);
														}
														for (argIdx in [1, 2])
														{
															for (part in Std.string(sub[argIdx]).split(','))
															{
																var cand = part.trim();
																if (cand.length > 0 && !charNames.contains(cand) && FileSystem.exists(rootDir + '/characters/$cand.json'))
																	charNames.push(cand);
															}
														}
													}
												}
											}
										}
									}

									for (cn in charNames)
									{
										var chAbs:String = null;
										var rootChar = rootDir + '/characters/$cn.json';
										if (FileSystem.exists(rootChar))
											chAbs = rootChar;
										else
										{
											chAbs = tryAddFallbackDisk('characters/$cn.json');
											tryAddFallbackDisk('characters/$cn.lua');
											tryAddFallbackDisk('characters/$cn.hx');
										}
										var chRawTxt:String = null;
										if (chAbs != null && FileSystem.exists(chAbs))
										{
											try { chRawTxt = File.getContent(chAbs); } catch (_:Dynamic) {}
										}
										else if (baseCharJsonTexts.exists(cn.toLowerCase()))
										{
											chRawTxt = baseCharJsonTexts.get(cn.toLowerCase());
										}
										if (chRawTxt != null)
										{
											try
											{
												var chObj:Dynamic = parseLooseJson(chRawTxt);
												if (chObj != null)
												{
													var isBaseAssetChar:Bool = (chAbs == null || chAbs.startsWith('assets/'));
													if (chObj.image != null)
													{
														for (part in Std.string(chObj.image).split(','))
														{
															if (!isBaseAssetChar)
																tryAddImageSetFallback(part);
															else
															{
																// even for base characters (e.g. gf-pixel), include any image override present inside the mod
																var pp = part.trim().replace('\\', '/');
																while (pp.startsWith('/')) pp = pp.substr(1);
																if (pp.toLowerCase().startsWith('images/')) pp = pp.substr(7);
																var ppl = pp.toLowerCase();
																if (ppl.endsWith('.png') || ppl.endsWith('.xml') || ppl.endsWith('.txt')) pp = pp.substr(0, pp.length - 4);
																if (pp.length > 0)
																{
																	for (ext in ['.png', '.xml', '.txt'])
																	{
																		var rCand = 'images/$pp$ext';
																		if (seenLower.exists(rCand.toLowerCase())) continue;
																		var fCand = rootDir + '/' + rCand;
																		if (FileSystem.exists(fCand) && !FileSystem.isDirectory(fCand))
																		{
																			try
																			{
																				var st = FileSystem.stat(fCand);
																				var crc = computeFileCrc(fCand);
																				seenLower.set(rCand.toLowerCase(), true);
																				list.push({p: rCand, s: st.size, c: crc});
																				totalBytes += st.size;
																			}
																			catch (_:Dynamic) {}
																		}
																	}
																}
															}
														}
													}
													var ic = (chObj.healthicon != null && Std.string(chObj.healthicon).trim().length > 0)
														? Std.string(chObj.healthicon).trim()
														: cn;
													tryAddIconEverywhere(ic);
												}
											}
											catch (_:Dynamic) {}
										}
										else
										{
											tryAddIconEverywhere(cn);
										}
									}
									if (songObj.stage != null)
									{
										var stn = Std.string(songObj.stage).trim();
										if (stn.length > 0)
										{
											var stAbs = tryAddFallbackDisk('stages/$stn.json');
											tryAddFallbackDisk('stages/$stn.lua');
											tryAddFallbackDisk('stages/$stn.hx');
											if (stAbs != null && !stAbs.startsWith('assets/'))
											{
												try
												{
													var stObj:Dynamic = Json.parse(File.getContent(stAbs));
													if (stObj != null && Std.isOfType(stObj.objects, Array))
													{
														for (o in (cast stObj.objects : Array<Dynamic>))
															if (o != null && o.image != null) tryAddImageSetFallback(Std.string(o.image));
													}
												}
												catch (_:Dynamic) {}
											}
										}
									}
									if (songObj.arrowSkin != null && Std.string(songObj.arrowSkin).trim().length > 0)
									{
										var as = Std.string(songObj.arrowSkin).trim();
										tryAddImageSetFallback(as);
										tryAddImageSetFallback('noteSkins/$as');
									}
									if (songObj.splashSkin != null && Std.string(songObj.splashSkin).trim().length > 0)
									{
										var ss = Std.string(songObj.splashSkin).trim();
										var ssNorm = ss.replace('\\', '/').toLowerCase();
										while (ssNorm.startsWith('/')) ssNorm = ssNorm.substr(1);
										if (ssNorm.startsWith('images/')) ssNorm = ssNorm.substr(7);
										var isBaseDefaultSplash = (ssNorm == 'notesplashes'
											|| ssNorm == 'notesplashes/notesplashes'
											|| ssNorm.startsWith('notesplashes/notesplashes-'));
										// never fallback-inject base-game noteSplashes/* into a mod's manifest/.opt
										if (!isBaseDefaultSplash)
										{
											tryAddImageSetFallback(ss);
											tryAddImageSetFallback(ss + ' ');
											if (!ssNorm.startsWith('notesplashes/') && !seenLower.exists('images/$ssNorm.xml'))
												tryAddImageSetFallback('noteSplashes/$ss');
										}
									}
								}
							}
							catch (_:Dynamic) {}
						}
					}
				}
			}

			// under _online_skins/<skinKey>/... so guests render them even without that mod installed
			for (sk in roomSkins)
			{
				for (sf in OnlineCharPreviewUtil.collectSkinTransferFiles(sk, safeMod))
				{
					if (!isSafeRelativePath(sf.rel) || seenLower.exists(sf.rel.toLowerCase())) continue;
					if (!FileSystem.exists(sf.abs) || FileSystem.isDirectory(sf.abs)) continue;
					try
					{
						var st = FileSystem.stat(sf.abs);
						var crc = computeFileCrc(sf.abs);
						seenLower.set(sf.rel.toLowerCase(), true);
						fallbackMap.set(sf.rel, {isAsset: false, src: sf.abs});
						list.push({p: sf.rel, s: st.size, c: crc});
						totalBytes += st.size;
					}
					catch (_:Dynamic) {}
				}
			}
			}
			catch (e:Dynamic)
			{
				trace('[OnlineModSync] buildManifestAsync worker error: $e');
			}

			// prioritize essential gameplay, scripts, charts, modcharts, and shaders ahead of decorative media
			list.sort(function(a:ModManifestEntry, b:ModManifestEntry):Int
			{
				inline function prio(p:String):Int
				{
					var l = p.toLowerCase();
					if (l.startsWith('data/') || l.startsWith('songs/') || l.startsWith('weeks/') || l.startsWith('modcharts/')
						|| l.startsWith('scripts/') || l.startsWith('shaders/') || l.startsWith('stages/')
						|| l.startsWith('custom_events/') || l.startsWith('custom_notetypes/')
						|| l.startsWith('characters/') || l.startsWith('_online_skins/')
						|| l == 'pack.json' || l == 'pack.png' || l == '_polymod_meta.json')
						return 0;
					return 1;
				}
				var pa = prio(a.p);
				var pb = prio(b.p);
				if (pa != pb) return pa - pb;
				return Reflect.compare(a.p, b.p);
			});

			OnlineManager.runOnMain(function()
			{
				_hostFallbackSources = fallbackMap;
				if (onDone != null) onDone(list, totalBytes);
			});
		});
	}

	static function loadOptCrcIndex(targetRoot:String):Map<String, String>
	{
		var out:Map<String, String> = new Map();
		var path = targetRoot + '/.opt_crcs.json';
		if (FileSystem.exists(path))
		{
			try
			{
				var parsed:Dynamic = Json.parse(File.getContent(path));
				if (parsed != null)
				{
					for (f in Reflect.fields(parsed))
						out.set(f, Std.string(Reflect.field(parsed, f)));
				}
			}
			catch (_:Dynamic) {}
		}
		return out;
	}

	static function saveOptCrcIndex(targetRoot:String, map:Map<String, String>)
	{
		try
		{
			var obj:Dynamic = {};
			for (k => v in map) Reflect.setField(obj, k, v);
			var path = targetRoot + '/.opt_crcs.json';
			ensureParentDir(path);
			var tmpPath = path + '.onlinepart';
			File.saveContent(tmpPath, Json.stringify(obj));
			atomicRenamePart(tmpPath, path);
		}
		catch (_:Dynamic) {}
	}

	static inline final SYNC_META_FILE:String = '/.sync_meta.json';

	static function loadSyncMetaIndex(targetRoot:String):Map<String, String>
	{
		var out:Map<String, String> = new Map();
		var path = targetRoot + SYNC_META_FILE;
		if (FileSystem.exists(path))
		{
			try
			{
				var parsed:Dynamic = Json.parse(File.getContent(path));
				if (parsed != null)
				{
					for (f in Reflect.fields(parsed))
						out.set(f.toLowerCase(), Std.string(Reflect.field(parsed, f)));
				}
			}
			catch (_:Dynamic) {}
		}
		return out;
	}

	static function saveSyncMetaIndex(targetRoot:String, map:Map<String, String>)
	{
		try
		{
			var obj:Dynamic = {};
			for (k => v in map) Reflect.setField(obj, k, v);
			var path = targetRoot + SYNC_META_FILE;
			ensureParentDir(path);
			var tmpPath = path + '.onlinepart';
			File.saveContent(tmpPath, Json.stringify(obj));
			atomicRenamePart(tmpPath, path);
		}
		catch (_:Dynamic) {}
	}

	static function isMediaOptEligible(relPath:String):Bool
	{
		if (relPath == null) return false;
		var lp = relPath.toLowerCase();
		return lp.endsWith('.png') || lp.endsWith('.xml') || lp.endsWith('.ogg') || lp.endsWith('.wav')
			|| lp.endsWith('.jpg') || lp.endsWith('.jpeg')
			|| lp.endsWith('.mp4') || lp.endsWith('.webm') || lp.endsWith('.mov') || lp.endsWith('.mkv');
	}

	static function formatSyncMetaTag(absPath:String, crc:String):String
	{
		try
		{
			var st = FileSystem.stat(absPath);
			var mt:Float = (st != null && st.mtime != null) ? Math.floor(st.mtime.getTime()) : 0.0;
			return st.size + '|' + mt + '|' + crc;
		}
		catch (_:Dynamic)
		{
			return '';
		}
	}

	static function matchesSyncMetaRaw(absPath:String, relLower:String, expectedSize:Int, expectedCrc:String, syncMeta:Map<String, String>):Bool
	{
		if (syncMeta == null) return false;
		var tag = syncMeta.get(relLower);
		if (tag == null || tag.length == 0) return false;
		try
		{
			var st = FileSystem.stat(absPath);
			if (st.size != expectedSize) return false;
			var mt:Float = (st.mtime != null) ? Math.floor(st.mtime.getTime()) : 0.0;
			var wantTag = st.size + '|' + mt + '|' + expectedCrc;
			return tag == wantTag;
		}
		catch (_:Dynamic)
		{
			return false;
		}
	}

	static function atomicRenamePart(partPath:String, destPath:String):String
	{
		var lastRenErr:Dynamic = null;
		for (att in 0...4)
		{
			if (FileSystem.exists(destPath))
			{
				try { FileSystem.deleteFile(destPath); } catch (_:Dynamic) {}
			}
			try
			{
				FileSystem.rename(partPath, destPath);
				return null;
			}
			catch (re:Dynamic)
			{
				lastRenErr = re;
				if (att < 3) Sys.sleep(0.05);
			}
		}
		return Std.string(lastRenErr);
	}

	static function collectLocalScriptPaths(permRoot:String, songSlug:String):Array<String>
	{
		var out:Array<String> = [];
		var dirsToCheck:Array<String> = ['scripts', 'modcharts', 'stages', 'custom_notetypes', 'custom_events'];
		if (songSlug != null && songSlug.length > 0)
			dirsToCheck.push('data/' + songSlug);

		function walk(relDir:String)
		{
			var full = permRoot + '/' + relDir;
			if (!FileSystem.exists(full) || !FileSystem.isDirectory(full)) return;
			try
			{
				for (item in FileSystem.readDirectory(full))
				{
					if (item.startsWith('.')) continue;
					var rel = relDir + '/' + item;
					var abs = full + '/' + item;
					if (FileSystem.isDirectory(abs)) walk(rel);
					else
					{
						var low = item.toLowerCase();
						if (low.endsWith('.lua') || low.endsWith('.hx') || low.endsWith('.hxc'))
							out.push(rel.replace('\\', '/'));
					}
				}
			}
			catch (_:Dynamic) {}
		}

		for (d in dirsToCheck) walk(d);
		return out;
	}

	static function classifyAlteredCategory(relPath:String):String
	{
		var low = relPath.toLowerCase();
		if (low.endsWith('.lua') || low.endsWith('.hx') || low.endsWith('.hxc') || low.endsWith('.frag') || low.endsWith('.vert'))
			return 'script';
		if (low.startsWith('characters/') || low.endsWith('.xml'))
			return 'char';
		if (low.endsWith('.png') || low.startsWith('images/'))
			return 'sprite';
		return 'other';
	}

	static function isTextLikeFile(relPath:String):Bool
	{
		if (relPath == null) return false;
		var low = relPath.toLowerCase();
		return low.endsWith('.lua') || low.endsWith('.hx') || low.endsWith('.hxc')
			|| low.endsWith('.frag') || low.endsWith('.vert') || low.endsWith('.glsl')
			|| low.endsWith('.txt') || low.endsWith('.xml') || low.endsWith('.json');
	}

	static function matchesTextBytesNormalizedCrc(bytes:Bytes, expectedSize:Int, expectedCrc:String):Bool
	{
		if (bytes == null || bytes.length <= 0 || bytes.length > 2097152) return false;
		if (expectedSize <= 0 || expectedSize > 2097152) return false;
		try
		{
			var raw = bytes.toString();
			if (raw == null) return false;
			var candidate:String = null;
			if (bytes.length > expectedSize)
			{
				candidate = raw.replace('\r\n', '\n');
			}
			else if (bytes.length < expectedSize)
			{
				var lfOnly = raw.replace('\r\n', '\n');
				candidate = lfOnly.replace('\n', '\r\n');
			}
			if (candidate == null) return false;
			var normBytes = Bytes.ofString(candidate);
			if (normBytes.length != expectedSize) return false;
			var hex = StringTools.hex(Crc32.make(normBytes), 8).toUpperCase();
			return hex == expectedCrc;
		}
		catch (_:Dynamic)
		{
			return false;
		}
	}

	static function matchesTextNormalizedCrc(absPath:String, expectedSize:Int, expectedCrc:String):Bool
	{
		try
		{
			var st = FileSystem.stat(absPath);
			if (st.size <= 0 || st.size > 2097152) return false;
			if (expectedSize <= 0 || expectedSize > 2097152) return false;
			var raw = File.getContent(absPath);
			if (raw == null) return false;
			var candidate:String = null;
			if (st.size > expectedSize)
			{
				candidate = raw.replace('\r\n', '\n');
			}
			else if (st.size < expectedSize)
			{
				var lfOnly = raw.replace('\r\n', '\n');
				candidate = lfOnly.replace('\n', '\r\n');
			}
			if (candidate == null) return false;
			var normBytes = Bytes.ofString(candidate);
			if (normBytes.length != expectedSize) return false;
			var hex = StringTools.hex(Crc32.make(normBytes), 8).toUpperCase();
			return hex == expectedCrc;
		}
		catch (_:Dynamic)
		{
			return false;
		}
	}

	static function resolveExistingSubdirCI(parentDir:String, targetName:String):String
	{
		if (parentDir == null || targetName == null || targetName.length == 0) return parentDir + targetName;
		var exact = parentDir + targetName;
		if (FileSystem.exists(exact) && FileSystem.isDirectory(exact)) return exact;
		try
		{
			if (!FileSystem.exists(parentDir) || !FileSystem.isDirectory(parentDir)) return exact;
			var wantLow = targetName.toLowerCase();
			for (item in FileSystem.readDirectory(parentDir))
			{
				if (item != null && item.toLowerCase() == wantLow)
				{
					var cand = parentDir + item;
					if (FileSystem.isDirectory(cand)) return cand;
				}
			}
		}
		catch (_:Dynamic) {}
		return exact;
	}

	static function resolveRelFileInRootCI(rootDir:String, relPath:String):String
	{
		if (rootDir == null || relPath == null || relPath.length == 0) return null;
		var exact = rootDir + '/' + relPath;
		if (FileSystem.exists(exact) && !FileSystem.isDirectory(exact)) return exact;
		var cur = rootDir;
		var parts = relPath.split('/');
		for (i in 0...parts.length)
		{
			var seg = parts[i];
			if (seg == null || seg.length == 0) return null;
			var nextExact = cur + '/' + seg;
			if (FileSystem.exists(nextExact))
			{
				cur = nextExact;
				continue;
			}
			var foundNext:String = null;
			try
			{
				if (!FileSystem.isDirectory(cur)) return null;
				var segLow = seg.toLowerCase();
				for (item in FileSystem.readDirectory(cur))
				{
					if (item != null && item.toLowerCase() == segLow)
					{
						foundNext = cur + '/' + item;
						break;
					}
				}
			}
			catch (_:Dynamic) { return null; }
			if (foundNext == null) return null;
			cur = foundNext;
		}
		return (FileSystem.exists(cur) && !FileSystem.isDirectory(cur)) ? cur : null;
	}

	static function matchesEngineBaseAsset(relPath:String, expectedSize:Int, expectedCrc:String):Bool
	{
		if (!isSafeRelativePath(relPath)) return false;
		for (baseRoot in ['assets/shared', 'assets', 'assets/base_game/shared', 'assets/base_game', 'assets/full_game/shared', 'assets/full_game'])
		{
			var abs = resolveRelFileInRootCI(baseRoot, relPath);
			if (abs == null) continue;
			try
			{
				var st = FileSystem.stat(abs);
				var okSize = (expectedSize == 0 || st.size > 0) && st.size == expectedSize;
				if (okSize && (expectedCrc == null || expectedCrc.length == 0 || computeFileCrc(abs) == expectedCrc))
					return true;
				if (expectedCrc != null && expectedCrc.length > 0 && isTextLikeFile(relPath) && matchesTextNormalizedCrc(abs, expectedSize, expectedCrc))
					return true;
			}
			catch (_:Dynamic) {}
		}
		for (assetId in ['assets/shared/' + relPath, 'assets/' + relPath])
		{
			try
			{
				if (!openfl.utils.Assets.exists(assetId)) continue;
				var bytes = openfl.utils.Assets.getBytes(assetId);
				if (bytes == null) continue;
				var okSize = (expectedSize == 0 || bytes.length > 0) && bytes.length == expectedSize;
				var hex = StringTools.hex(Crc32.make(bytes), 8).toUpperCase();
				if (okSize && (expectedCrc == null || expectedCrc.length == 0 || hex == expectedCrc))
					return true;
				if (expectedCrc != null && expectedCrc.length > 0 && isTextLikeFile(relPath) && matchesTextBytesNormalizedCrc(bytes, expectedSize, expectedCrc))
					return true;
			}
			catch (_:Dynamic) {}
		}
		return false;
	}

	static function isReusableMirrorMediaFile(relPath:String):Bool
	{
		if (relPath == null || relPath.length == 0) return false;
		var low = relPath.replace('\\', '/').toLowerCase();
		if (low.startsWith('_online_skins/')) return false;
		return low.endsWith('.png') || low.endsWith('.jpg') || low.endsWith('.jpeg')
			|| low.endsWith('.webp') || low.endsWith('.bmp')
			|| low.endsWith('.ogg') || low.endsWith('.wav') || low.endsWith('.mp3') || low.endsWith('.flac')
			|| low.endsWith('.mp4') || low.endsWith('.webm') || low.endsWith('.mov')
			|| low.endsWith('.mkv') || low.endsWith('.vdim')
			|| low.endsWith('.ttf') || low.endsWith('.otf') || low.endsWith('.fnt')
			|| low.endsWith('.xml');
	}

	public static function diffManifestAsync(
		modFolder:String,
		songPath:String,
		manifest:Array<ModManifestEntry>,
		isTemporaryCache:Bool,
		streamOptimized:Bool,
		onDone:ModDiffResult->Void,
		streamOptExtreme:Bool = false,
		hostMirrorUrl:String = ''
	)
	{
		Thread.create(function()
		{
			var missing:Array<Int> = [];
			var missingBytes = 0;
			var alteredCount = 0;
			var alteredScripts = 0;
			var alteredChars = 0;
			var alteredSprites = 0;
			var extraScripts = 0;
			var requireStrictCache = false;

			try
			{
			var safeMod = sanitizeModFolder(modFolder);
			var cacheRoot = getGuestTargetRoot(safeMod, true);
			var permRoot = resolveExistingSubdirCI(mobile.StorageUtil.getModsDirectory(), safeMod);
			var hasPermFolder = (safeMod != BASE_ONLINE_MOD_FOLDER) && FileSystem.exists(permRoot) && FileSystem.isDirectory(permRoot);
			var localMirrorUrl = hasPermFolder ? online.mods.GameBananaClient.getLocalModUrl(safeMod) : '';
			var remoteMirrorUrl = (hostMirrorUrl != null && hostMirrorUrl.length > 0) ? online.mods.GameBananaClient.sanitizeMirrorUrl(hostMirrorUrl) : '';
			var sameMirrorMod = (hasPermFolder && localMirrorUrl.length > 0 && remoteMirrorUrl.length > 0
				&& localMirrorUrl.toLowerCase() == remoteMirrorUrl.toLowerCase());

			var manifestSet:Map<String, Bool> = new Map();
			for (entry in manifest)
			{
				if (entry != null && isSafeRelativePath(entry.p))
					manifestSet.set(entry.p.toLowerCase(), true);
			}

			// detect extra/modified scripts in permanent mods/<mod>/ that aren't in the song provider's manifest
			if (hasPermFolder && isTemporaryCache)
			{
				var songSlug = (songPath != null && songPath.length > 0) ? backend.Paths.formatToSongPath(songPath) : '';
				for (scrRel in collectLocalScriptPaths(permRoot, songSlug))
				{
					// only flag extra global/song scripts that would automatically run during the match
					var low = scrRel.toLowerCase();
					var isAutoRun = low.startsWith('scripts/') || (songSlug.length > 0 && low.startsWith('data/' + songSlug + '/'));
					if (isAutoRun && !manifestSet.exists(low))
						extraScripts++;
				}
			}

			var relToIdx:Map<String, Int> = new Map();
			for (i in 0...manifest.length)
			{
				var me = manifest[i];
				if (me != null && isSafeRelativePath(me.p))
					relToIdx.set(me.p.toLowerCase(), i);
			}
			var modePrefix = streamOptExtreme ? 'E:' : 'L:';
			function isOptEntryValidIn(mapLower:Map<String, String>, idx:Int, fileSize:Int):Bool
			{
				if (!streamOptimized || mapLower == null) return false;
				var me = manifest[idx];
				if (me == null || me.p == null) return false;
				// Never trust .opt_crcs.json for non-media data/script/chart files (JSON/HX/Lua/HXC/shaders/txt):
				// streamOptimized never rewrites them, so raw size/CRC must always match.
				var lp = me.p.toLowerCase();
				if (!lp.endsWith('.png') && !lp.endsWith('.xml') && !lp.endsWith('.ogg') && !lp.endsWith('.wav')
					&& !lp.endsWith('.jpg') && !lp.endsWith('.jpeg')
					&& !lp.endsWith('.mp4') && !lp.endsWith('.webm') && !lp.endsWith('.mov') && !lp.endsWith('.mkv'))
					return false;
				var savedTag = mapLower.get(lp);
				if (savedTag == null) return false;
				if (savedTag == (modePrefix + me.c + ':' + fileSize)) return true;
				return !streamOptExtreme && (savedTag == (me.c + ':' + fileSize) || savedTag == me.c);
			}

			// Also load mods/<mod>/.opt_crcs.json so previously downloaded optimized media files
			// are recognized instead of triggering alteredCount -> full re-download into modsCache/.
			var permOptCrcsLower:Map<String, String> = null;
			if (hasPermFolder && streamOptimized)
			{
				var pOpt = loadOptCrcIndex(permRoot);
				if (pOpt.keys().hasNext())
				{
					permOptCrcsLower = new Map();
					for (k => v in pOpt)
						permOptCrcsLower.set(k.toLowerCase(), v);
				}
			}
			function isPermOptPairIntact(idx:Int, fileSize:Int):Bool
			{
				if (!isOptEntryValidIn(permOptCrcsLower, idx, fileSize)) return false;
				var low = manifest[idx].p.toLowerCase();
				if (!low.endsWith('.png') && !low.endsWith('.xml')) return true;
				var compKey = low.substr(0, low.length - 4) + (low.endsWith('.png') ? '.xml' : '.png');
				if (!relToIdx.exists(compKey)) return true;
				var compIdx = relToIdx.get(compKey);
				var compAbs = resolveRelFileInRootCI(permRoot, manifest[compIdx].p);
				if (compAbs == null) return false;
				try
				{
					var compSz = FileSystem.stat(compAbs).size;
					if (manifest[compIdx].s > 0 && compSz <= 0) return false;
					return isOptEntryValidIn(permOptCrcsLower, compIdx, compSz);
				}
				catch (_:Dynamic)
				{
					return false;
				}
			}

			// audit permanent mods/<mod>/ against the song provider's exact CRC32 & size
			var permMatches:Array<Bool> = [for (_ in 0...manifest.length) false];
			var permMatchedPaths:Array<String> = [for (_ in 0...manifest.length) null];
			var permMatchedOptTags:Array<String> = [for (_ in 0...manifest.length) null];
			var permMissingCount = 0;
			if (hasPermFolder)
			{
				for (i in 0...manifest.length)
				{
					var entry = manifest[i];
					if (entry == null || !isSafeRelativePath(entry.p)) continue;
					var permAbs = resolveRelFileInRootCI(permRoot, entry.p);
					if (permAbs != null)
					{
						try
						{
							var st = FileSystem.stat(permAbs);
							var okSize = (entry.s == 0 || st.size > 0) && st.size == entry.s;
							var okCrc = okSize && (entry.c == null || entry.c.length == 0 || computeFileCrc(permAbs) == entry.c);
							if (!okCrc && entry.c != null && entry.c.length > 0 && isTextLikeFile(entry.p))
								okCrc = matchesTextNormalizedCrc(permAbs, entry.s, entry.c);
							var matchedOptTag:String = null;
							if (!okCrc && streamOptimized && (entry.s == 0 || st.size > 0) && isPermOptPairIntact(i, st.size))
							{
								okCrc = true;
								matchedOptTag = permOptCrcsLower.get(entry.p.toLowerCase());
							}
							if (!okCrc && sameMirrorMod && st.size > 0 && isReusableMirrorMediaFile(entry.p))
								okCrc = true;
							if (okCrc)
							{
								permMatches[i] = true;
								permMatchedPaths[i] = permAbs;
								permMatchedOptTags[i] = matchedOptTag;
							}
							else
							{
								alteredCount++;
								switch (classifyAlteredCategory(entry.p))
								{
									case 'script': alteredScripts++;
									case 'char': alteredChars++;
									case 'sprite': alteredSprites++;
									default:
								}
							}
						}
						catch (_:Dynamic) {}
					}
					else
					{
						var lpMiss = entry.p.toLowerCase();
						if (!lpMiss.startsWith('_online_skins/') && !matchesEngineBaseAsset(entry.p, entry.s, entry.c))
							permMissingCount++;
					}
				}
			}

			// if guest's permanent copy of the mod is altered, incomplete, or has extra auto-run scripts
			// isolate the match inside modsCache/<mod>/ so local files never mix with host's version
			requireStrictCache = hasPermFolder && (alteredCount > 0 || extraScripts > 0 || permMissingCount > 0);
			var allPermClean = hasPermFolder && !requireStrictCache;
			var effectiveTemp = isTemporaryCache || requireStrictCache;
			var targetRoot = getGuestTargetRoot(safeMod, effectiveTemp);
			var optCrcs = streamOptimized ? loadOptCrcIndex(targetRoot) : new Map<String, String>();
			var syncMeta = effectiveTemp ? loadSyncMetaIndex(targetRoot) : new Map<String, String>();
			var syncMetaDirty = false;
			var cacheOptCrcs = (streamOptimized && !effectiveTemp && FileSystem.exists(cacheRoot)) ? loadOptCrcIndex(cacheRoot) : null;
			var optCrcsLower:Map<String, String> = new Map();
			var cacheOptCrcsLower:Map<String, String> = new Map();
			if (streamOptimized)
			{
				for (k => v in optCrcs)
					optCrcsLower.set(k.toLowerCase(), v);
				if (cacheOptCrcs != null)
					for (k => v in cacheOptCrcs)
						cacheOptCrcsLower.set(k.toLowerCase(), v);
			}
			function isOptEntryValid(idx:Int, fileSize:Int):Bool
			{
				return isOptEntryValidIn(optCrcsLower, idx, fileSize);
			}
			function isOptPairIntact(idx:Int, fileSize:Int):Bool
			{
				if (!isOptEntryValid(idx, fileSize)) return false;
				var low = manifest[idx].p.toLowerCase();
				if (!low.endsWith('.png') && !low.endsWith('.xml')) return true;
				var compKey = low.substr(0, low.length - 4) + (low.endsWith('.png') ? '.xml' : '.png');
				if (!relToIdx.exists(compKey)) return true;
				var compIdx = relToIdx.get(compKey);
				var compAbs = resolveRelFileInRootCI(targetRoot, manifest[compIdx].p);
				if (compAbs == null) return false;
				try
				{
					var compSz = FileSystem.stat(compAbs).size;
					if (manifest[compIdx].s > 0 && compSz <= 0) return false;
					return isOptEntryValid(compIdx, compSz);
				}
				catch (_:Dynamic)
				{
					return false;
				}
			}

			var migratedOptDirty = false;
			// whenever running isolated out of modsCache/<mod>/ and permanent copy is absent/altered/incomplete
			// (when permanent mods/<mod>/ is 100% clean & complete, avoid duplicating it into modsCache/)
			if (effectiveTemp && !allPermClean)
			{
				for (i in 0...manifest.length)
				{
					if (!permMatches[i]) continue;
					var entry = manifest[i];
					var dstAbs = cacheRoot + '/' + entry.p;
					var alreadyGood = false;
					if (FileSystem.exists(dstAbs) && !FileSystem.isDirectory(dstAbs))
					{
						try
						{
							var st = FileSystem.stat(dstAbs);
							if (streamOptimized && isOptPairIntact(i, st.size))
								alreadyGood = true;
							if (!alreadyGood && st.size == entry.s && (entry.c == null || entry.c.length == 0 || computeFileCrc(dstAbs) == entry.c))
								alreadyGood = true;
						}
						catch (_:Dynamic) {}
					}
					if (!alreadyGood)
					{
						try
						{
							var srcAbs = permMatchedPaths[i] != null ? permMatchedPaths[i] : (permRoot + '/' + entry.p);
							ensureParentDir(dstAbs);
							File.copy(srcAbs, dstAbs);
							var optTag = permMatchedOptTags[i];
							if (optTag != null && optTag.length > 0)
							{
								optCrcs.set(entry.p, optTag);
								optCrcsLower.set(entry.p.toLowerCase(), optTag);
								migratedOptDirty = true;
							}
							else if (entry.c != null && entry.c.length > 0)
							{
								var tagM = formatSyncMetaTag(dstAbs, entry.c);
								if (tagM.length > 0) { syncMeta.set(entry.p.toLowerCase(), tagM); syncMetaDirty = true; }
							}
						}
						catch (_:Dynamic) {}
					}
				}
			}
			for (i in 0...manifest.length)
			{
				var entry = manifest[i];
				if (entry == null || !isSafeRelativePath(entry.p)) continue;

				// if local permanent mod already matches this file bit-for-bit, skip redundant targetRoot stat/CRC
				var matches = permMatches[i];
				if (!matches)
				{
					var abs = resolveRelFileInRootCI(targetRoot, entry.p);
					if (abs != null)
					{
						try
						{
							var st = FileSystem.stat(abs);
							var nonEmptyOk = (entry.s == 0 || st.size > 0);
							if (nonEmptyOk)
							{
								if (streamOptimized && isOptPairIntact(i, st.size))
									matches = true;
								var relLowChk = entry.p.toLowerCase();
								if (!matches && effectiveTemp && entry.c != null && entry.c.length > 0 && matchesSyncMetaRaw(abs, relLowChk, entry.s, entry.c, syncMeta))
									matches = true;
								if (!matches && st.size == entry.s && (entry.c == null || entry.c.length == 0 || computeFileCrc(abs) == entry.c))
								{
									matches = true;
									if (effectiveTemp && entry.c != null && entry.c.length > 0)
									{
										var tagV = formatSyncMetaTag(abs, entry.c);
										if (tagV.length > 0) { syncMeta.set(relLowChk, tagV); syncMetaDirty = true; }
									}
								}
								if (!matches && entry.c != null && entry.c.length > 0 && isTextLikeFile(entry.p) && matchesTextNormalizedCrc(abs, entry.s, entry.c))
									matches = true;
							}
						}
						catch (_:Dynamic) {}
					}
				}
				// if a previous release cached matching files in modsCache/<mod>/, migrate cleanly into mods/<mod>/ at 0B network cost
				if (!matches && !effectiveTemp && FileSystem.exists(cacheRoot))
				{
					var cAbs = resolveRelFileInRootCI(cacheRoot, entry.p);
					if (cAbs != null)
					{
						try
						{
							var cst = FileSystem.stat(cAbs);
							var cOk = (entry.s == 0 || cst.size > 0);
							var cOptOk = cOk && streamOptimized && cacheOptCrcsLower != null && isOptEntryValidIn(cacheOptCrcsLower, i, cst.size);
							var cRawOk = cOk && cst.size == entry.s && (entry.c == null || entry.c.length == 0 || computeFileCrc(cAbs) == entry.c);
							if (!cRawOk && cOk && entry.c != null && entry.c.length > 0 && isTextLikeFile(entry.p))
								cRawOk = matchesTextNormalizedCrc(cAbs, entry.s, entry.c);
							if (cOptOk || cRawOk)
							{
								var dstAbs = targetRoot + '/' + entry.p;
								ensureParentDir(dstAbs);
								File.copy(cAbs, dstAbs);
								matches = true;
								if (cOptOk && entry.c != null && entry.c.length > 0)
								{
									optCrcs.set(entry.p, cacheOptCrcsLower.get(entry.p.toLowerCase()));
									optCrcsLower.set(entry.p.toLowerCase(), cacheOptCrcsLower.get(entry.p.toLowerCase()));
									migratedOptDirty = true;
								}
							}
						}
						catch (_:Dynamic) {}
					}
				}
				// if manifest included engine base-game fallback files that match locally at 0B, reuse directly
				if (!matches && matchesEngineBaseAsset(entry.p, entry.s, entry.c))
				{
					matches = true;
				}

				if (!matches)
				{
					var relMiss = entry.p.toLowerCase();
					if (syncMeta.exists(relMiss)) { syncMeta.remove(relMiss); syncMetaDirty = true; }
					missing.push(i);
					missingBytes += entry.s;
				}
			}
			if (migratedOptDirty)
				saveOptCrcIndex(targetRoot, optCrcs);
			if (syncMetaDirty && effectiveTemp)
				saveSyncMetaIndex(targetRoot, syncMeta);

			// always download Sparrow .png and .xml companions together in optimized mode so repacked UVs never desync
			if (streamOptimized && missing.length > 0)
			{
				var missingSet:Map<Int, Bool> = new Map();
				for (mIdx in missing) missingSet.set(mIdx, true);
				var initialMissing = missing.copy();
				for (mIdx in initialMissing)
				{
					var me = manifest[mIdx];
					if (me == null || !isSafeRelativePath(me.p)) continue;
					var low = me.p.toLowerCase();
					if (!low.endsWith('.png') && !low.endsWith('.xml')) continue;
					var compKey = low.substr(0, low.length - 4) + (low.endsWith('.png') ? '.xml' : '.png');
					if (relToIdx.exists(compKey))
					{
						var compIdx = relToIdx.get(compKey);
						if (!missingSet.exists(compIdx))
						{
							missingSet.set(compIdx, true);
							missing.push(compIdx);
							missingBytes += manifest[compIdx].s;
						}
					}
				}
			}

			// also prune any stale auto-run scripts & root rating overrides inside modsCache/<mod>/ that aren't in the current manifest
			if (effectiveTemp && FileSystem.exists(cacheRoot))
			{
				var songSlug = (songPath != null && songPath.length > 0) ? backend.Paths.formatToSongPath(songPath) : '';
				for (staleScr in collectLocalScriptPaths(cacheRoot, songSlug))
				{
					if (!manifestSet.exists(staleScr.toLowerCase()))
					{
						try { FileSystem.deleteFile(cacheRoot + '/' + staleScr); } catch (_:Dynamic) {}
					}
				}
				var staleRatings:Array<String> = [
					'images/sick.png', 'images/good.png', 'images/bad.png', 'images/shit.png', 'images/combo.png',
					'images/num0.png', 'images/num1.png', 'images/num2.png', 'images/num3.png', 'images/num4.png',
					'images/num5.png', 'images/num6.png', 'images/num7.png', 'images/num8.png', 'images/num9.png'
				];
				for (sr in staleRatings)
				{
					if (!manifestSet.exists(sr))
					{
						var absSr = cacheRoot + '/' + sr;
						if (FileSystem.exists(absSr) && !FileSystem.isDirectory(absSr))
							try { FileSystem.deleteFile(absSr); } catch (_:Dynamic) {}
					}
				}
			}

			}
			catch (e:Dynamic)
			{
				trace('[OnlineModSync] diffManifestAsync worker error: $e');
			}

			var res:ModDiffResult = {
				missing: missing,
				missingBytes: missingBytes,
				alteredCount: alteredCount,
				alteredScripts: alteredScripts,
				alteredChars: alteredChars,
				alteredSprites: alteredSprites,
				extraScripts: extraScripts,
				requireStrictCache: requireStrictCache
			};

			OnlineManager.runOnMain(function()
			{
				if (onDone != null) onDone(res);
			});
		});
	}

	public static function clearUploadReadCache()
	{
		if (UPLOAD_READ_CACHE_MAX_BYTES <= 0) return;
		_uploadReadCacheMutex.acquire();
		_uploadReadCache.clear();
		_uploadReadCacheBytes = 0;
		_uploadReadCacheMutex.release();
	}

	static function getCachedUploadBytes(absPath:String, fileSize:Int, fileMtime:Float):Bytes
	{
		if (UPLOAD_READ_CACHE_MAX_BYTES <= 0 || fileSize <= 0 || fileSize > UPLOAD_READ_CACHE_MAX_FILE)
			return null;

		var nowT = Sys.time();
		_uploadReadCacheMutex.acquire();
		var hit = _uploadReadCache.get(absPath);
		if (hit != null && hit.size == fileSize && Math.abs(hit.mtime - fileMtime) < 0.001)
		{
			hit.lastUse = nowT;
			var outBytes = hit.bytes;
			_uploadReadCacheMutex.release();
			return outBytes;
		}
		_uploadReadCacheMutex.release();

		// perform disk read outside lock so concurrent upload threads never block each other on I/O
		var loaded:Bytes = null;
		try
		{
			loaded = File.getBytes(absPath);
		}
		catch (_:Dynamic)
		{
			loaded = null;
		}
		if (loaded == null || loaded.length != fileSize) return null;

		_uploadReadCacheMutex.acquire();
		var prev = _uploadReadCache.get(absPath);
		if (prev != null)
		{
			_uploadReadCacheBytes -= prev.size;
			if (_uploadReadCacheBytes < 0) _uploadReadCacheBytes = 0;
			_uploadReadCache.remove(absPath);
		}
		while (_uploadReadCacheBytes + fileSize > UPLOAD_READ_CACHE_MAX_BYTES)
		{
			var oldestKey:String = null;
			var oldestT = 1e30;
			for (k => v in _uploadReadCache)
			{
				if (v.lastUse < oldestT)
				{
					oldestT = v.lastUse;
					oldestKey = k;
				}
			}
			if (oldestKey == null) break;
			var rem = _uploadReadCache.get(oldestKey);
			_uploadReadCache.remove(oldestKey);
			if (rem != null)
			{
				_uploadReadCacheBytes -= rem.size;
				if (_uploadReadCacheBytes < 0) _uploadReadCacheBytes = 0;
			}
		}
		if (_uploadReadCacheBytes + fileSize <= UPLOAD_READ_CACHE_MAX_BYTES)
		{
			_uploadReadCache.set(absPath, {bytes: loaded, size: fileSize, mtime: fileMtime, lastUse: Sys.time()});
			_uploadReadCacheBytes += fileSize;
		}
		_uploadReadCacheMutex.release();
		return loaded;
	}

	static function resolveGuestSeedFile(rootDir:String, cacheDir:String, entry:ModManifestEntry, preferCacheFirst:Bool, streamOptimized:Bool):String
	{
		if (entry == null || entry.p == null || !isSafeRelativePath(entry.p)) return null;
		var firstPath:String = preferCacheFirst ? (cacheDir + '/' + entry.p) : (rootDir + '/' + entry.p);
		var secondPath:String = preferCacheFirst ? (rootDir + '/' + entry.p) : (cacheDir + '/' + entry.p);
		var firstOk = FileSystem.exists(firstPath) && !FileSystem.isDirectory(firstPath);
		var secondOk = FileSystem.exists(secondPath) && !FileSystem.isDirectory(secondPath);
		if (!firstOk && !secondOk) return null;
		if (!streamOptimized)
		{
			if (firstOk)
			{
				try { if (FileSystem.stat(firstPath).size == entry.s) return firstPath; } catch (_:Dynamic) {}
			}
			if (secondOk)
			{
				try { if (FileSystem.stat(secondPath).size == entry.s) return secondPath; } catch (_:Dynamic) {}
			}
			return null;
		}
		if (firstOk)
		{
			try { if (entry.s == 0 || FileSystem.stat(firstPath).size > 0) return firstPath; } catch (_:Dynamic) {}
		}
		if (secondOk)
		{
			try { if (entry.s == 0 || FileSystem.stat(secondPath).size > 0) return secondPath; } catch (_:Dynamic) {}
		}
		return null;
	}

	public static function verifySeedFilesReady(
		modFolder:String,
		manifest:Array<ModManifestEntry>,
		requestedIndices:Array<Int>,
		preferCacheFirst:Bool,
		streamOptimized:Bool
	):Bool
	{
		if (manifest == null || requestedIndices == null || requestedIndices.length == 0) return false;
		var safeMod = sanitizeModFolder(modFolder);
		if (safeMod.length == 0 || safeMod == BASE_ONLINE_MOD_FOLDER) return false;
		var rootDir = resolveHostSourceRoot(safeMod);
		var cacheDir = getGuestTargetRoot(safeMod, true);
		for (idx in requestedIndices)
		{
			if (idx < 0 || idx >= manifest.length) return false;
			if (resolveGuestSeedFile(rootDir, cacheDir, manifest[idx], preferCacheFirst, streamOptimized) == null)
				return false;
		}
		return true;
	}

	public static function cancelAll()
	{
		++_prewarmToken;
		_uploadsMutex.acquire();
		for (job in _activeUploads) job.cancelled = true;
		_activeUploads.clear();
		_explicitCancelledIds.clear();
		_lastUploadWireBytes.clear();
		_uploadsMutex.release();
		_extCharIdxMutex.acquire();
		_extCharIdxCache.clear();
		_extCharIdxMutex.release();
		clearUploadReadCache();

		_dlMutex.acquire();
		flushOptCrcsSnapshotLocked();
		_dlGen++;
		var hadWorker:Bool = _dlWorkerStarted;
		if (hadWorker)
			_dlQueue = [{kind: 2, gen: _dlGen, data: null, tid: '', sendAck: null, onAllComplete: null}];
		else
			_dlQueue = [];
		_dlQueueBytes = 0;
		_activeDownloadId = '';
		_downloadAcceptedSrcTid = '';
		_dlMutex.release();
		if (hadWorker) _dlLock.release();

		_cacheMutex.acquire();
		if (_crcCacheCount > 512)
		{
			_crcCache.clear();
			_crcCacheCount = 0;
		}
		_cacheMutex.release();

		_progMutex.acquire();
		progress = makeEmptyProgress();
		_progMutex.release();
	}

	public static function cancelTransfer(transferId:String)
	{
		_uploadsMutex.acquire();
		if (transferId != null && transferId.length > 0)
			_explicitCancelledIds.set(transferId, true);
		var wasSilentJob = false;
		var job = _activeUploads.get(transferId);
		if (job != null)
		{
			wasSilentJob = job.silent;
			job.cancelled = true;
			_activeUploads.remove(transferId);
		}
		var stillUploading = false;
		var anyUploadsLeft = false;
		for (remJob in _activeUploads)
		{
			if (remJob != null)
			{
				anyUploadsLeft = true;
				if (!remJob.silent) stillUploading = true;
			}
		}
		_uploadsMutex.release();
		if (!anyUploadsLeft) clearUploadReadCache();

		var wokeDl = false;
		_dlMutex.acquire();
		if (transferId == _activeDownloadId)
		{
			flushOptCrcsSnapshotLocked();
			_dlGen++;
			if (_dlWorkerStarted)
			{
				_dlQueue = [{kind: 2, gen: _dlGen, data: null, tid: transferId, sendAck: null, onAllComplete: null}];
				wokeDl = true;
			}
			else
				_dlQueue = [];
			_dlQueueBytes = 0;
			_activeDownloadId = '';
			_downloadAcceptedSrcTid = '';
		}
		var noDl = (_activeDownloadId.length == 0);
		_dlMutex.release();
		if (wokeDl) _dlLock.release();

		if (!wasSilentJob && !stillUploading && noDl)
		{
			_progMutex.acquire();
			progress = makeEmptyProgress();
			_progMutex.release();
		}
		else if (!wasSilentJob && stillUploading)
		{
			publishAggregatedHostProgress();
		}
	}

	public static function onHostAck(transferId:String, seq:Int)
	{
		_uploadsMutex.acquire();
		var job = _activeUploads.get(transferId);
		if (job != null && seq > job.ackedSeq)
			job.ackedSeq = seq;
		_uploadsMutex.release();
	}

	static function isJobCancelled(transferId:String):Bool
	{
		_uploadsMutex.acquire();
		var job = _activeUploads.get(transferId);
		var c = (job == null || job.cancelled);
		_uploadsMutex.release();
		return c;
	}

	public static function wasExplicitlyCancelled(transferId:String):Bool
	{
		if (transferId == null || transferId.length == 0) return false;
		_uploadsMutex.acquire();
		var res = _explicitCancelledIds.exists(transferId);
		_uploadsMutex.release();
		return res;
	}

	static function getJobAckedSeq(transferId:String):Int
	{
		_uploadsMutex.acquire();
		var job = _activeUploads.get(transferId);
		var a = job != null ? job.ackedSeq : 0;
		_uploadsMutex.release();
		return a;
	}

	public static function startHostUpload(
		transferId:String,
		modFolder:String,
		manifest:Array<ModManifestEntry>,
		requestedIndices:Array<Int>,
		streamOptimized:Bool,
		sendBinaryFn:Bytes->Bool,
		onFinished:String->Bool->Void,
		streamOptExtreme:Bool = false,
		preserveProgressOnEnd:Bool = false,
		allowBundle:Bool = false,
		silent:Bool = false,
		isGuestSeed:Bool = false,
		preferCacheFirst:Bool = false,
		useLz4:Bool = false
	)
	{
		if (!silent) ++_prewarmToken;
		// guest seeders already hold host's exact bytes on disk (optimized or raw)
		var effectiveStreamOpt:Bool = isGuestSeed ? false : streamOptimized;
		var safeMod = sanitizeModFolder(modFolder);
		var rootDir = resolveHostSourceRoot(safeMod);
		var cacheDir = getGuestTargetRoot(safeMod, true);
		var optRoot = getHostOptMirrorRoot(safeMod, streamOptExtreme);

		var totalBytes = 0;
		for (idx in requestedIndices)
		{
			if (idx >= 0 && idx < manifest.length)
				totalBytes += manifest[idx].s;
		}
		var manifestTotalBytes = 0.0;
		if (manifest != null)
		{
			for (me in manifest)
				if (me != null && me.s > 0) manifestTotalBytes += me.s;
		}
		var resumeBaseBytes:Float = (manifestTotalBytes >= totalBytes) ? (manifestTotalBytes - totalBytes) : 0.0;

		var job:HostUploadJob = {
			transferId: transferId,
			modFolder: safeMod,
			cancelled: false,
			ackedSeq: 0,
			silent: silent,
			isOptimizing: streamOptimized,
			filesDone: 0,
			totalFiles: requestedIndices.length,
			bytesDone: 0,
			totalBytes: totalBytes,
			manifestTotalBytes: manifestTotalBytes,
			resumeBaseBytes: resumeBaseBytes,
			sourceBytesDone: 0.0,
			wireBytesDone: 0.0,
			pngOptCount: 0,
			oggOptCount: 0,
			speedBps: 0.0,
			currentFile: streamOptimized ? 'Optimizing & streaming...' : 'Streaming...',
			transport: ''
		};
		_uploadsMutex.acquire();
		_explicitCancelledIds.remove(transferId);
		_activeUploads.set(transferId, job);
		_uploadsMutex.release();

		if (!silent)
			publishAggregatedHostProgress();

		Thread.create(function()
		{
			var ok = true;
			var seq = 0;
			var sentBytes = 0;
			var hostSrcBytesDone:Float = 0;
			var hostWireBytesDone:Float = 0;
			var hostPngOpt = 0;
			var hostOggOpt = 0;
			var filesDone = 0;
			var startTime = Sys.time();
			var tidBytes = Bytes.ofString(transferId);

			try
			{

			// both characters load onto the philly lobby rooftop right after Inst.ogg & chart JSON
			var activeCharNames:Map<String, Bool> = new Map();
			var activeCharImgPrefixes:Array<String> = [];
			function resolveDiskForRel(relPath:String):String
			{
				if (isGuestSeed)
				{
					var firstP = preferCacheFirst ? (cacheDir + '/' + relPath) : (rootDir + '/' + relPath);
					if (FileSystem.exists(firstP) && !FileSystem.isDirectory(firstP)) return firstP;
					var secondP = preferCacheFirst ? (rootDir + '/' + relPath) : (cacheDir + '/' + relPath);
					if (FileSystem.exists(secondP) && !FileSystem.isDirectory(secondP)) return secondP;
					return null;
				}
				var direct = rootDir + '/' + relPath;
				if (FileSystem.exists(direct) && !FileSystem.isDirectory(direct)) return direct;
				var cached = cacheDir + '/' + relPath;
				if (FileSystem.exists(cached) && !FileSystem.isDirectory(cached)) return cached;
				var fb = _hostFallbackSources.get(relPath);
				if (fb != null && !fb.isAsset && FileSystem.exists(fb.src)) return fb.src;
				return null;
			}
			function addPriorityImgPrefix(rawImg:String)
			{
				if (rawImg == null) return;
				var p = rawImg.trim().replace('\\', '/').toLowerCase();
				while (p.startsWith('/')) p = p.substr(1);
				if (p.startsWith('images/')) p = p.substr(7);
				if (p.endsWith('.png') || p.endsWith('.xml') || p.endsWith('.txt')) p = p.substr(0, p.length - 4);
				while (p.endsWith('/')) p = p.substr(0, p.length - 1);
				if (p.length > 0 && !activeCharImgPrefixes.contains(p))
					activeCharImgPrefixes.push(p);
			}
			for (entry in manifest)
			{
				if (entry == null || entry.p == null) continue;
				var lp = entry.p.toLowerCase();
				if (!lp.endsWith('.json')) continue;
				var isChartLike = (lp.startsWith('data/') || lp.indexOf('/data/') >= 0 || lp.indexOf('/charts/') >= 0);
				if (!isChartLike || lp.indexOf('events.json') >= 0 || lp.indexOf('dialogue') >= 0) continue;
				var absChart = resolveDiskForRel(entry.p);
				if (absChart == null) continue;
				try
				{
					var parsed:Dynamic = parseLooseJson(File.getContent(absChart));
					if (parsed == null) continue;
					var songObj:Dynamic = (parsed.song != null && !Std.isOfType(parsed.song, String)) ? parsed.song : parsed;
					if (songObj != null)
					{
						if (songObj.player1 != null) activeCharNames.set(Std.string(songObj.player1).trim().toLowerCase(), true);
						if (songObj.player2 != null) activeCharNames.set(Std.string(songObj.player2).trim().toLowerCase(), true);
					}
					if (parsed.playData != null && parsed.playData.characters != null)
					{
						var vc:Dynamic = parsed.playData.characters;
						if (vc.player != null) activeCharNames.set(Std.string(vc.player).trim().toLowerCase(), true);
						if (vc.opponent != null) activeCharNames.set(Std.string(vc.opponent).trim().toLowerCase(), true);
					}
					if (Std.isOfType(parsed.strumLines, Array))
					{
						for (sl in (cast parsed.strumLines : Array<Dynamic>))
						{
							if (sl != null && Std.isOfType(sl.characters, Array))
							{
								var arr:Array<Dynamic> = cast sl.characters;
								if (arr.length > 0 && arr[0] != null)
									activeCharNames.set(Std.string(arr[0]).trim().toLowerCase(), true);
							}
						}
					}
				}
				catch (_:Dynamic) {}
			}
			if (Lambda.count(activeCharNames) > 0)
			{
				for (entry in manifest)
				{
					if (entry == null || entry.p == null) continue;
					var lp = entry.p.toLowerCase();
					var isCharDef = ((lp.startsWith('characters/') || lp.indexOf('/characters/') >= 0) && (lp.endsWith('.json') || lp.endsWith('.xml')));
					if (!isCharDef) continue;
					var baseName = lp.substr(lp.lastIndexOf('/') + 1);
					var dotIdx = baseName.lastIndexOf('.');
					var charKey = dotIdx > 0 ? baseName.substr(0, dotIdx) : baseName;
					if (!activeCharNames.exists(charKey)) continue;
					var absChar = resolveDiskForRel(entry.p);
					if (absChar == null) continue;
					try
					{
						var rawDef = File.getContent(absChar);
						if (lp.endsWith('.json'))
						{
							var co:Dynamic = parseLooseJson(rawDef);
							if (co != null)
							{
								if (co.image != null)
									for (part in Std.string(co.image).split(',')) addPriorityImgPrefix(part);
								if (co.assetPath != null)
									addPriorityImgPrefix(Std.string(co.assetPath));
							}
						}
						else if (lp.endsWith('.xml'))
						{
							var sprRe = ~/sprite\s*=\s*["']([^"']+)["']/i;
							if (sprRe.match(rawDef))
							{
								addPriorityImgPrefix('characters/' + sprRe.matched(1));
								addPriorityImgPrefix(sprRe.matched(1));
							}
							else
							{
								addPriorityImgPrefix('characters/' + charKey);
								addPriorityImgPrefix(charKey);
							}
						}
					}
					catch (_:Dynamic) {}
				}
			}

			// 5-Tier priority stream order
			function streamPriority(idx:Int):Int
			{
				if (idx < 0 || idx >= manifest.length || manifest[idx] == null) return 4;
				var entry = manifest[idx];
				var lp = entry.p.toLowerCase();
				if ((lp.startsWith('songs/') || lp.indexOf('/songs/') >= 0) && lp.endsWith('.ogg') && (lp.indexOf('/inst') >= 0 || lp.indexOf('/song/inst') >= 0)) return 0;
				if ((lp.startsWith('data/') || lp.indexOf('/data/') >= 0 || lp.startsWith('songs/') || lp.indexOf('/songs/') >= 0) && lp.endsWith('.json')) return 1;
				if (lp.startsWith('_online_skins/')) return 2;
				// tier 2: active player1/player2 character defs + sprite sheets/atlases
				if (lp.startsWith('characters/') || lp.indexOf('/characters/') >= 0)
				{
					var bn = lp.substr(lp.lastIndexOf('/') + 1);
					var di = bn.lastIndexOf('.');
					var ck = di > 0 ? bn.substr(0, di) : bn;
					if (activeCharNames.exists(ck)) return 2;
				}
				if (activeCharImgPrefixes.length > 0 && (lp.startsWith('images/') || lp.indexOf('/images/') >= 0))
				{
					var imgPos = lp.indexOf('images/');
					var imgSub = imgPos >= 0 ? lp.substr(imgPos + 7) : lp;
					for (pref in activeCharImgPrefixes)
					{
						if (imgSub == pref + '.png' || imgSub == pref + '.xml' || imgSub == pref + '.txt'
							|| imgSub == pref + '.json' || imgSub.startsWith(pref + '/'))
							return 2;
					}
				}
				if (lp.startsWith('images/icons/') || lp.indexOf('/images/icons/') >= 0) return 2;
				// tier 3: small non-audio, non-video scripts/metadata/shaders
				var isHeavyMedia = lp.endsWith('.ogg') || lp.endsWith('.wav') || lp.endsWith('.mp4') || lp.endsWith('.webm') || lp.endsWith('.mov') || lp.endsWith('.mkv');
				if (!isHeavyMedia && entry.s <= 131072) return 3;
				return 4;
			}
			var orderedIndices = requestedIndices.copy();
			var requestedRelSet:Map<String, Bool> = new Map();
			for (rIdx in requestedIndices)
			{
				if (rIdx >= 0 && rIdx < manifest.length && manifest[rIdx] != null && isSafeRelativePath(manifest[rIdx].p))
					requestedRelSet.set(manifest[rIdx].p.toLowerCase(), true);
			}
			orderedIndices.sort(function(a, b)
			{
				var pa = streamPriority(a);
				var pb = streamPriority(b);
				if (pa != pb) return pa - pb;
				var sa = (a >= 0 && a < manifest.length) ? manifest[a].s : 0;
				var sb = (b >= 0 && b < manifest.length) ? manifest[b].s : 0;
				return sa - sb;
			});
			var count = orderedIndices.length;

			// out-of-order producer-consumer ready queue when streamOptimized == true
			var readyQueue:Array<{idx:Int, prio:Int, res:{path:String, origBytes:Int, optBytes:Int, kind:String}}> = [];
			var readyMutex = new Mutex();
			var nextOptSlot = 0;
			var workersFinished = 0;
			var useOptPipe = (effectiveStreamOpt && count > 0);
			var actualWorkers = 0;

			if (useOptPipe)
			{
				++_prewarmToken;
				var optWorkers:Int = silent
					? 1
					: (mobile.StorageUtil.isLowRamDevice() ? 1 : (#if mobile 2 #else 3 #end));
				actualWorkers = Std.int(Math.min(optWorkers, count));
				for (_ in 0...actualWorkers)
				{
					Thread.create(function()
					{
						while (!isJobCancelled(transferId))
						{
							// backpressure: never optimize far ahead of the network sender on large full mod syncs
							while (!isJobCancelled(transferId))
							{
								readyMutex.acquire();
								var qLen = readyQueue.length;
								readyMutex.release();
								if (qLen < 6) break;
								Sys.sleep(0.02);
							}
							if (isJobCancelled(transferId)) break;

							readyMutex.acquire();
							var slot = nextOptSlot++;
							readyMutex.release();
							if (slot >= count) break;

							var fIdx = orderedIndices[slot];
							var fPrio = streamPriority(fIdx);
							var res:{path:String, origBytes:Int, optBytes:Int, kind:String} = {path: '', origBytes: 0, optBytes: 0, kind: 'copy'};
							if (fIdx >= 0 && fIdx < manifest.length)
							{
								var entry = manifest[fIdx];
								if (entry != null && isSafeRelativePath(entry.p))
								{
									var srcAbs = rootDir + '/' + entry.p;
									var isFb = false;
									if (!FileSystem.exists(srcAbs))
									{
										var cacheAbs = cacheDir + '/' + entry.p;
										if (FileSystem.exists(cacheAbs))
										{
											srcAbs = cacheAbs;
										}
										else
										{
											var fb = _hostFallbackSources.get(entry.p);
											if (fb != null && !fb.isAsset) { srcAbs = fb.src; isFb = true; }
										}
									}
									if (FileSystem.exists(srcAbs))
									{
										var allowRepack = isCompanionPairFullyRequested(srcAbs, entry.p, requestedRelSet);
										res = prepareOptimizedFile(srcAbs, entry.p, entry.c, optRoot, isFb, streamOptExtreme, rootDir, allowRepack, requestedRelSet);
									}
								}
							}
							readyMutex.acquire();
							readyQueue.push({idx: fIdx, prio: fPrio, res: res});
							readyMutex.release();
						}
						readyMutex.acquire();
						workersFinished++;
						readyMutex.release();
					});
				}
			}

			var zlibLevel = 1;
			var isLanTransfer:Bool = OnlineManager.isLanMode;
			var isP2PTransport = (!isLanTransfer && !preserveProgressOnEnd);
			var lowRamHost:Bool = #if android mobile.StorageUtil.isLowRamDevice() #else false #end;
			var ultraLowHost:Bool = #if android mobile.StorageUtil.isUltraLowRamDevice() #else false #end;
			var effChunkSize:Int = (isLanTransfer || isP2PTransport) ? (ultraLowHost ? 131072 : 262144) : 131072;
			// adaptive chunk window: high throughput on PC, RAM-bounded on low-RAM Android to prevent 128 MB in-flight OOMs
			var effMaxInFlight:Int = isP2PTransport ? (ultraLowHost ? 48 : (lowRamHost ? 96 : 256)) : (lowRamHost ? 32 : 64);
			var ackWaitTimeout:Float = isP2PTransport ? 60.0 : 25.0;
			var lastSpeedSampleTime = Sys.time();
			var lastSpeedSampleEffBytes = 0.0;
			var ewmaSpeedBps = 0.0;

			var lz4Scratch:Bytes = null;
			// streaming micro-file bundle accumulator: packs small files (<= 32 KB, or <= 64 KB text) into 1 frame
			var bundleItems:Array<{idx:Int, data:Bytes, path:String}> = [];
			var bundleRawBytes = 0;
			var bundleWireBytes = 2;
			var bundleHasCompressible = false;
			function flushMicroBundle():Bool
			{
				if (bundleItems.length == 0) return true;
				var rawTotal = 2;
				for (bi in bundleItems) rawTotal += 8 + bi.data.length;
				var rawBuf = Bytes.alloc(rawTotal);
				rawBuf.set(0, (bundleItems.length >>> 8) & 0xFF);
				rawBuf.set(1, bundleItems.length & 0xFF);
				var wp = 2;
				var lastPath = '';
				for (bi in bundleItems)
				{
					writeU32BE(rawBuf, wp, bi.idx); wp += 4;
					writeU32BE(rawBuf, wp, bi.data.length); wp += 4;
					if (bi.data.length > 0)
					{
						rawBuf.blit(wp, bi.data, 0, bi.data.length);
						wp += bi.data.length;
					}
					lastPath = bi.path;
				}
				var bFlags = 0;
				var bPayload:Bytes = rawBuf;
				var bPayloadLen:Int = rawBuf.length;
				if (bundleHasCompressible)
				{
					try
					{
						if (useLz4)
						{
							var needCap = FastCodec.HEADER_BYTES + rawBuf.length;
							if (lz4Scratch == null || lz4Scratch.length < needCap)
								lz4Scratch = Bytes.alloc(needCap);
							var written = FastCodec.compressInto(rawBuf, lz4Scratch);
							if (written > 0 && written < rawBuf.length)
							{
								bPayload = lz4Scratch;
								bPayloadLen = written;
								bFlags |= FLAG_LZ4;
							}
						}
						else
						{
							var comp:Bytes = Compress.run(rawBuf, zlibLevel);
							if (comp != null && comp.length < rawBuf.length)
							{
								bPayload = comp;
								bPayloadLen = comp.length;
								bFlags |= FLAG_COMPRESSED;
							}
						}
					}
					catch (_:Dynamic) {}
				}

				var waitStart = Sys.time();
				var prevAcked = getJobAckedSeq(transferId);
				while (seq - prevAcked >= effMaxInFlight && !isJobCancelled(transferId))
				{
					var curAcked = getJobAckedSeq(transferId);
					if (curAcked > prevAcked)
					{
						prevAcked = curAcked;
						waitStart = Sys.time();
					}
					if (Sys.time() - waitStart > ackWaitTimeout) return false;
					Sys.sleep(0.001);
				}
				if (isJobCancelled(transferId)) return false;

				seq++;
				var pkt = buildBundlePacketSlice(tidBytes, seq, bFlags, bPayload, bPayloadLen);
				var sentOk = sendBinaryFn(pkt);
				if (sentOk)
				{
					sentBytes += bundleRawBytes;
					filesDone += bundleItems.length;
					var nowT = Sys.time();
					var effDone:Float = (hostSrcBytesDone > sentBytes) ? hostSrcBytesDone : sentBytes;
					var sampleDt:Float = nowT - lastSpeedSampleTime;
					if (sampleDt >= 0.25)
					{
						var instBps = Math.max(0.0, effDone - lastSpeedSampleEffBytes) / sampleDt;
						ewmaSpeedBps = (ewmaSpeedBps <= 1.0) ? instBps : (ewmaSpeedBps * 0.65 + instBps * 0.35);
						lastSpeedSampleTime = nowT;
						lastSpeedSampleEffBytes = effDone;
					}
					var dt = Math.max(0.05, nowT - startTime);
					var repSpeed:Float = (ewmaSpeedBps > 512.0) ? ewmaSpeedBps : (effDone / dt);
					if (!silent)
						publishAggregatedHostProgress(transferId, sentBytes, filesDone, hostSrcBytesDone, hostWireBytesDone, hostPngOpt, hostOggOpt, repSpeed, lastPath);
				}
				bundleItems.resize(0);
				bundleRawBytes = 0;
				bundleWireBytes = 2;
				bundleHasCompressible = false;
				return sentOk;
			}

			for (slot in 0...count)
			{
				if (isJobCancelled(transferId)) { ok = false; break; }
				var idx = -1;
				var slotOpt:{path:String, origBytes:Int, optBytes:Int, kind:String} = null;
				if (useOptPipe)
				{
					while (!isJobCancelled(transferId))
					{
						readyMutex.acquire();
						var popped:{idx:Int, prio:Int, res:{path:String, origBytes:Int, optBytes:Int, kind:String}} = null;
						if (readyQueue.length > 0)
						{
							var bestI = 0;
							var bestPrio:Int = readyQueue[0].prio;
							for (qi in 1...readyQueue.length)
							{
								if (readyQueue[qi].prio < bestPrio)
								{
									bestPrio = readyQueue[qi].prio;
									bestI = qi;
								}
							}
							popped = readyQueue.splice(bestI, 1)[0];
						}
						var doneWorkers = workersFinished;
						readyMutex.release();
						if (popped != null)
						{
							idx = popped.idx;
							slotOpt = popped.res;
							break;
						}
						if (doneWorkers >= actualWorkers) break;
						Sys.sleep(0.001);
					}
					if (isJobCancelled(transferId)) { ok = false; break; }
					if (idx < 0) break;
				}
				else
				{
					idx = orderedIndices[slot];
				}
				if (idx < 0 || idx >= manifest.length) continue;

				var entry = manifest[idx];
				if (!isSafeRelativePath(entry.p)) continue;

				var rawDiskSrc = '';
				if (isGuestSeed)
				{
					var seedResolved = resolveGuestSeedFile(rootDir, cacheDir, entry, preferCacheFirst, streamOptimized);
					if (seedResolved == null) { ok = false; break; }
					rawDiskSrc = seedResolved;
				}
				else
				{
					var baseSrc = (safeMod == BASE_ONLINE_MOD_FOLDER) ? _hostBaseSources.get(entry.p) : _hostFallbackSources.get(entry.p);
					if (baseSrc != null && baseSrc.isAsset)
					{
						// never call lime.utils.Assets.getBytes from a worker thread
						trace('[OnlineModSync] Skipping unstaged asset in worker: ' + baseSrc.src);
						filesDone++;
						continue;
					}

					rawDiskSrc = (baseSrc != null && !baseSrc.isAsset) ? baseSrc.src : (rootDir + '/' + entry.p);
					if (baseSrc == null && !FileSystem.exists(rawDiskSrc))
					{
						var cacheDiskSrc = cacheDir + '/' + entry.p;
						if (FileSystem.exists(cacheDiskSrc)) rawDiskSrc = cacheDiskSrc;
					}
				}
				var absPath:String = (slotOpt != null && slotOpt.path != null && slotOpt.path.length > 0 && FileSystem.exists(slotOpt.path))
					? slotOpt.path
					: rawDiskSrc;

				if (absPath.length == 0 || !FileSystem.exists(absPath)) { filesDone++; continue; }

				var fileSize = 0;
				var fileMtime = 0.0;
				try
				{
					var st = FileSystem.stat(absPath);
					fileSize = st.size;
					fileMtime = st.mtime != null ? st.mtime.getTime() : 0.0;
				}
				catch (_:Dynamic)
				{
					if (absPath != rawDiskSrc && FileSystem.exists(rawDiskSrc))
					{
						absPath = rawDiskSrc;
						try
						{
							var st2 = FileSystem.stat(absPath);
							fileSize = st2.size;
							fileMtime = st2.mtime != null ? st2.mtime.getTime() : 0.0;
						}
						catch (_:Dynamic) { filesDone++; continue; }
					}
					else
					{
						filesDone++;
						continue;
					}
				}
				var curOrigFileBytes:Float = (slotOpt != null) ? slotOpt.origBytes : entry.s;
				var prevHostSrcBytes:Float = hostSrcBytesDone;
				if (slotOpt != null)
				{
					hostSrcBytesDone += slotOpt.origBytes;
					hostWireBytesDone += slotOpt.optBytes;
					if (slotOpt.kind == 'png') hostPngOpt++;
					else if (slotOpt.kind == 'ogg') hostOggOpt++;
				}
				else
				{
					hostSrcBytesDone += entry.s;
					hostWireBytesDone += fileSize;
				}
				var itemIsText:Bool = isCompressible(entry.p);
				var itemBundleCap:Int = itemIsText ? BUNDLE_MAX_TEXT_ITEM_BYTES : BUNDLE_MAX_ITEM_BYTES;
				if (allowBundle && fileSize <= itemBundleCap)
				{
					var smallBytes:Bytes = null;
					if (fileSize == 0)
					{
						smallBytes = Bytes.alloc(0);
					}
					else
					{
						smallBytes = getCachedUploadBytes(absPath, fileSize, fileMtime);
						if (smallBytes == null)
						{
							try { smallBytes = File.getBytes(absPath); } catch (_:Dynamic) { smallBytes = null; }
						}
					}
					if (smallBytes != null)
					{
						var nextWire:Int = bundleWireBytes + 8 + smallBytes.length;
						if (bundleItems.length > 0 && (bundleItems.length >= BUNDLE_MAX_ITEMS || nextWire > BUNDLE_MAX_RAW_BYTES))
						{
							if (!flushMicroBundle()) { ok = false; break; }
						}
						bundleItems.push({idx: idx, data: smallBytes, path: entry.p});
						bundleRawBytes += smallBytes.length;
						bundleWireBytes += 8 + smallBytes.length;
						if (itemIsText && smallBytes.length > 64) bundleHasCompressible = true;
						if (bundleItems.length >= BUNDLE_MAX_ITEMS || bundleWireBytes >= BUNDLE_MAX_RAW_BYTES)
						{
							if (!flushMicroBundle()) { ok = false; break; }
						}
						continue;
					}
				}

				var compressThis = itemIsText && fileSize > 256;

				try
				{
					var cachedFileBytes:Bytes = (fileSize > 0) ? getCachedUploadBytes(absPath, fileSize, fileMtime) : null;
					var inp:sys.io.FileInput = (cachedFileBytes == null && fileSize > 0) ? File.read(absPath, true) : null;
					var offset = 0;
					var buf = (inp != null) ? Bytes.alloc(effChunkSize) : null;

					if (fileSize == 0)
					{
						seq++;
						var pkt = buildChunkPacket(tidBytes, seq, idx, 0, 0, FLAG_EOF, Bytes.alloc(0));
						if (!sendBinaryFn(pkt)) { if (inp != null) inp.close(); ok = false; break; }
					}
					else
					{
						while (offset < fileSize)
						{
							if (isJobCancelled(transferId)) { ok = false; break; }

							var waitStart = Sys.time();
							var prevAcked = getJobAckedSeq(transferId);
							while (seq - prevAcked >= effMaxInFlight && !isJobCancelled(transferId))
							{
								var curAcked = getJobAckedSeq(transferId);
								if (curAcked > prevAcked)
								{
									prevAcked = curAcked;
									waitStart = Sys.time();
								}
								if (Sys.time() - waitStart > ackWaitTimeout) { ok = false; break; }
								Sys.sleep(0.001);
							}
							if (!ok || isJobCancelled(transferId)) break;

							var toRead = Std.int(Math.min(effChunkSize, fileSize - offset));
							var n = 0;
							var rawSlice:Bytes = null;
							if (cachedFileBytes != null)
							{
								n = toRead;
								rawSlice = cachedFileBytes.sub(offset, n);
							}
							else if (inp != null && buf != null)
							{
								try { n = inp.readBytes(buf, 0, toRead); } catch (_:haxe.io.Eof) { n = 0; }
								if (n > 0) rawSlice = buf.sub(0, n);
							}
							if (n <= 0 || rawSlice == null) break;
							var flags = 0;
							var payload:Bytes = rawSlice;
							var payloadLen:Int = rawSlice.length;
							if (compressThis)
							{
								try
								{
									if (useLz4)
									{
										var needCap = FastCodec.HEADER_BYTES + rawSlice.length;
										if (lz4Scratch == null || lz4Scratch.length < needCap)
											lz4Scratch = Bytes.alloc(needCap);
										var written = FastCodec.compressInto(rawSlice, lz4Scratch);
										if (written > 0 && written < rawSlice.length)
										{
											payload = lz4Scratch;
											payloadLen = written;
											flags |= FLAG_LZ4;
										}
									}
									else
									{
										var comp:Bytes = Compress.run(rawSlice, zlibLevel);
										if (comp != null && comp.length < rawSlice.length)
										{
											payload = comp;
											payloadLen = comp.length;
											flags |= FLAG_COMPRESSED;
										}
									}
								}
								catch (_:Dynamic) {}
							}

							if (offset + n >= fileSize) flags |= FLAG_EOF;
							seq++;
							var pkt = buildChunkPacketSlice(tidBytes, seq, idx, offset, fileSize, flags, payload, payloadLen);
							if (!sendBinaryFn(pkt)) { ok = false; break; }

							offset += n;
							sentBytes += n;

							var nowT = Sys.time();
							var fileFrac:Float = (fileSize > 0) ? Math.min(1.0, offset / fileSize) : 1.0;
							var curSrcDone:Float = prevHostSrcBytes + curOrigFileBytes * fileFrac;
							var effDone:Float = (curSrcDone > sentBytes) ? curSrcDone : sentBytes;
							var sampleDt:Float = nowT - lastSpeedSampleTime;
							if (sampleDt >= 0.25)
							{
								var instBps = Math.max(0.0, effDone - lastSpeedSampleEffBytes) / sampleDt;
								ewmaSpeedBps = (ewmaSpeedBps <= 1.0) ? instBps : (ewmaSpeedBps * 0.65 + instBps * 0.35);
								lastSpeedSampleTime = nowT;
								lastSpeedSampleEffBytes = effDone;
							}
							var dt = Math.max(0.05, nowT - startTime);
							var repSpeed:Float = (ewmaSpeedBps > 512.0) ? ewmaSpeedBps : (effDone / dt);
							if (!silent)
							{
								publishAggregatedHostProgress(transferId, sentBytes, filesDone, curSrcDone, hostWireBytesDone, hostPngOpt, hostOggOpt, repSpeed, entry.p);
							}
							else if (OnlineManager.inMatch)
							{
								Sys.sleep(0.002);
							}
						}
					}
					if (inp != null) inp.close();
				}
				catch (_:Dynamic) {}

				if (!ok) break;
				filesDone++;
			}
			if (ok && allowBundle && bundleItems.length > 0)
			{
				if (!flushMicroBundle()) ok = false;
			}
			}
			catch (e:Dynamic)
			{
				ok = false;
				if (!silent) trace('[OnlineModSync] startHostUpload worker error: $e');
			}

			var wasCancelled = isJobCancelled(transferId);
			_uploadsMutex.acquire();
			_activeUploads.remove(transferId);
			_lastUploadWireBytes.set(transferId, hostWireBytesDone > 0 ? hostWireBytesDone : sentBytes);
			var anyVisibleLeft = false;
			var anyUploadsLeft = false;
			for (remJob in _activeUploads)
			{
				if (remJob != null)
				{
					anyUploadsLeft = true;
					if (!remJob.silent) anyVisibleLeft = true;
				}
			}
			_uploadsMutex.release();
			if (!anyUploadsLeft) clearUploadReadCache();

			if (!silent && !anyVisibleLeft && !(preserveProgressOnEnd && ok && !wasCancelled))
			{
				_progMutex.acquire();
				progress = makeEmptyProgress();
				_progMutex.release();
			}
			else if (!silent && anyVisibleLeft)
			{
				publishAggregatedHostProgress();
			}

			OnlineManager.runOnMain(function()
			{
				if (onFinished != null) onFinished(transferId, ok && !wasCancelled);
			});
		});
	}

	static var _lastUploadWireBytes:Map<String, Float> = new Map();

	public static function takeLastUploadWireBytes(transferId:String):Float
	{
		#if sys
		_uploadsMutex.acquire();
		var v:Float = _lastUploadWireBytes.exists(transferId) ? _lastUploadWireBytes.get(transferId) : 0;
		_lastUploadWireBytes.remove(transferId);
		_uploadsMutex.release();
		return v;
		#else
		return 0;
		#end
	}

	static function buildChunkPacket(tidBytes:Bytes, seq:Int, fileIdx:Int, offset:Int, fileTotalSize:Int, flags:Int, payload:Bytes):Bytes
		return buildChunkPacketSlice(tidBytes, seq, fileIdx, offset, fileTotalSize, flags, payload, payload != null ? payload.length : 0);

	static function buildChunkPacketSlice(tidBytes:Bytes, seq:Int, fileIdx:Int, offset:Int, fileTotalSize:Int, flags:Int, payload:Bytes, payloadLen:Int):Bytes
	{
		var safeLen = (payload != null && payloadLen > 0) ? Std.int(Math.min(payloadLen, payload.length)) : 0;
		var headerLen:Int = 2 + tidBytes.length + 17;
		var out = Bytes.alloc(headerLen + safeLen);
		var p = 0;
		out.set(p++, MAGIC_MOD_CHUNK);
		out.set(p++, tidBytes.length);
		out.blit(p, tidBytes, 0, tidBytes.length);
		p += tidBytes.length;

		writeU32BE(out, p, seq); p += 4;
		writeU32BE(out, p, fileIdx); p += 4;
		writeU32BE(out, p, offset); p += 4;
		writeU32BE(out, p, fileTotalSize); p += 4;
		out.set(p++, flags);
		if (safeLen > 0)
			out.blit(p, payload, 0, safeLen);
		return out;
	}

	static function buildBundlePacketSlice(tidBytes:Bytes, seq:Int, flags:Int, payload:Bytes, payloadLen:Int):Bytes
	{
		var safeLen = (payload != null && payloadLen > 0) ? Std.int(Math.min(payloadLen, payload.length)) : 0;
		var headerLen:Int = 2 + tidBytes.length + 5;
		var out = Bytes.alloc(headerLen + safeLen);
		var p = 0;
		out.set(p++, MAGIC_MOD_BUNDLE);
		out.set(p++, tidBytes.length);
		out.blit(p, tidBytes, 0, tidBytes.length);
		p += tidBytes.length;

		writeU32BE(out, p, seq); p += 4;
		out.set(p++, flags);
		if (safeLen > 0)
			out.blit(p, payload, 0, safeLen);
		return out;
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

	static var _downloadMaxPercent:Int = 0;

	static function ensureDownloadWorkerStarted()
	{
		_dlMutex.acquire();
		if (_dlWorkerStarted)
		{
			_dlMutex.release();
			return;
		}
		_dlWorkerStarted = true;
		_dlMutex.release();

		Thread.create(function()
		{
			while (true)
			{
				var item:{kind:Int, gen:Int, data:Bytes, tid:String, sendAck:String->Int->Int->Int->Void, onAllComplete:String->Void} = null;
				var curGen = 0;
				_dlMutex.acquire();
				if (_dlQueue.length > 0)
				{
					item = _dlQueue.shift();
					if (item != null && item.data != null)
					{
						_dlQueueBytes -= item.data.length;
						if (_dlQueueBytes < 0) _dlQueueBytes = 0;
					}
				}
				curGen = _dlGen;
				_dlMutex.release();

				if (item == null)
				{
					// true blocking lock wait
					_dlLock.wait();
					continue;
				}
				if (item.kind == 2)
				{
					if (_downloadOpenFile != null)
					{
						try { _downloadOpenFile.close(); } catch (_:Dynamic) {}
						_downloadOpenFile = null;
						_downloadOpenIdx = -1;
					}
					// do not clear _downloadExpectedIndices here: beginGuestDownload already
					// resets and populates it under _dlMutex before queueing kind == 2
					continue;
				}
				if (item.gen != curGen) continue;
				if (item.kind == 0)
				{
					processGuestBinaryChunkOnWorker(item.data, item.sendAck, item.onAllComplete);
				}
				else if (item.kind == 1)
				{
					if (item.tid == _activeDownloadId)
						finishGuestDownload(item.tid, item.onAllComplete);
				}
			}
		});
	}

	public static function beginGuestDownload(
		transferId:String,
		modFolder:String,
		manifest:Array<ModManifestEntry>,
		missingIndices:Array<Int>,
		missingBytes:Int,
		isTemporaryCache:Bool,
		streamOptimized:Bool,
		streamOptExtreme:Bool = false
	)
	{
		var manifestTot = 0.0;
		if (manifest != null)
		{
			for (me in manifest)
				if (me != null && me.s > 0) manifestTot += me.s;
		}
		var resumeBase:Float = (manifestTot > missingBytes) ? (manifestTot - missingBytes) : 0.0;
		var initPct:Int = (manifestTot > 0 && resumeBase > 0)
			? Std.int(Math.min(99, Math.round((resumeBase / manifestTot) * 100)))
			: 0;

		_dlMutex.acquire();
		flushOptCrcsSnapshotLocked();
		_dlGen++;
		_dlQueue = [{kind: 2, gen: _dlGen, data: null, tid: '', sendAck: null, onAllComplete: null}];
		_dlQueueBytes = 0;
		_activeDownloadId = transferId;
		_downloadAcceptedSrcTid = '';
		_downloadModFolder = sanitizeModFolder(modFolder);
		_downloadIsTempCache = isTemporaryCache;
		_downloadIsOptimized = streamOptimized;
		_downloadIsExtreme = streamOptimized && streamOptExtreme;
		_downloadDestRoot = getGuestTargetRoot(_downloadModFolder, isTemporaryCache);
		_downloadManifest = manifest;
		_downloadTotalFiles = missingIndices.length;
		_downloadTotalBytes = missingBytes;
		_downloadManifestTotalBytes = manifestTot;
		_downloadResumeBaseBytes = resumeBase;
		_downloadFilesDone = 0;
		_downloadBytesDone = 0;
		_downloadSourceBytesDone = 0;
		_downloadMaxPercent = initPct;
		_downloadWireBytesDone = 0;
		_downloadPngOptCount = 0;
		_downloadOggOptCount = 0;
		_downloadStartTime = Sys.time();
		_downloadLastSpeedTime = 0;
		_downloadLastSpeedBytes = 0;
		_downloadEwmaSpeedBps = 0;
		_downloadChunkCount = 0;
		_downloadCurFileBytes = 0;
		_downloadLastAckStamp = 0.0;
		_downloadOptDirtyCount = 0;
		_downloadLastOptSaveAt = Sys.time();
		_downloadSyncDirtyCount = 0;
		_downloadLastSyncSaveAt = Sys.time();
		_downloadExpectedIndices = new Map();
		lastDownloadMissingCount = 0;
		lastDownloadSampleMissing = '';
		for (idx in missingIndices) _downloadExpectedIndices.set(idx, true);
		_downloadOptCrcs = streamOptimized ? loadOptCrcIndex(_downloadDestRoot) : new Map<String, String>();
		_downloadSyncMeta = isTemporaryCache ? loadSyncMetaIndex(_downloadDestRoot) : new Map<String, String>();
		_dlMutex.release();
		ensureDownloadWorkerStarted();
		_dlLock.release();

		ensureParentDir(_downloadDestRoot + '/dummy');

		_progMutex.acquire();
		progress = {
			active: true,
			isUploading: false,
			isOptimizing: streamOptimized,
			transferId: transferId,
			modFolder: _downloadModFolder,
			filesDone: 0,
			totalFiles: _downloadTotalFiles,
			bytesDone: 0,
			totalBytes: _downloadTotalBytes,
			sourceBytesDone: resumeBase,
			wireBytesDone: 0,
			pngOptCount: 0,
			oggOptCount: 0,
			speedBps: 0,
			currentFile: streamOptimized ? 'Waiting for Host stream optimization...' : 'Connecting...',
			percent: initPct,
			transport: ''
		};
		_progMutex.release();
	}

	public static function handleGuestBinaryChunk(data:Bytes, sendAckFn:String->Int->Int->Int->Void, onAllComplete:String->Void)
	{
		if (data == null || data.length < 8) return;
		var magic:Int = data.get(0);
		if (magic != MAGIC_MOD_CHUNK && magic != MAGIC_MOD_BUNDLE) return;
		ensureDownloadWorkerStarted();
		var maxQueueBytes:Int = #if android (mobile.StorageUtil.isUltraLowRamDevice() ? (16 * 1024 * 1024) : (mobile.StorageUtil.isLowRamDevice() ? (24 * 1024 * 1024) : (64 * 1024 * 1024))) #else (96 * 1024 * 1024) #end;
		var pushed = false;
		_dlMutex.acquire();
		var curGen = _dlGen;
		var hasActive = (_activeDownloadId.length > 0);
		if (hasActive)
		{
			// drop any stale-generation queued entries first to keep memory bounded
			if (_dlQueueBytes + data.length > maxQueueBytes && _dlQueue.length > 0)
			{
				var qi = 0;
				while (qi < _dlQueue.length)
				{
					var qe = _dlQueue[qi];
					if (qe != null && qe.kind == 0 && qe.gen != curGen)
					{
						if (qe.data != null) _dlQueueBytes -= qe.data.length;
						_dlQueue.splice(qi, 1);
					}
					else qi++;
				}
				if (_dlQueueBytes < 0) _dlQueueBytes = 0;
			}
			_dlQueue.push({kind: 0, gen: curGen, data: data, tid: '', sendAck: sendAckFn, onAllComplete: onAllComplete});
			_dlQueueBytes += data.length;
			pushed = true;
		}
		_dlMutex.release();
		if (pushed) _dlLock.release();
	}

	public static function setAcceptedDownloadSrcTid(transferId:String, srcTid:String):Void
	{
		if (transferId == null || srcTid == null) return;
		var cleanSrc = srcTid.trim();
		if (cleanSrc.length == 0) return;
		_dlMutex.acquire();
		if (transferId == _activeDownloadId)
			_downloadAcceptedSrcTid = cleanSrc;
		_dlMutex.release();
	}

	static function matchesActiveDownloadTid(pktTid:String):String
	{
		if (pktTid == null || pktTid.length == 0 || _downloadDestRoot.length == 0) return '';
		_dlMutex.acquire();
		var curActive = _activeDownloadId;
		var curSrc = _downloadAcceptedSrcTid;
		_dlMutex.release();
		if (curActive.length == 0) return '';
		if (pktTid == curActive || (curSrc.length > 0 && pktTid == curSrc)) return curActive;
		return '';
	}

	static function processGuestBinaryBundleOnWorker(data:Bytes, sendAckFn:String->Int->Int->Int->Void, onAllComplete:String->Void)
	{
		if (data == null || data.length < 8 || data.get(0) != MAGIC_MOD_BUNDLE) return;
		var tidLen:Int = data.get(1);
		if (tidLen <= 0 || 2 + tidLen + 5 > data.length) return;
		var tid:String = data.getString(2, tidLen);
		var effTid:String = matchesActiveDownloadTid(tid);
		if (effTid.length == 0) return;

		var p:Int = 2 + tidLen;
		var seq:Int = readU32BE(data, p); p += 4;
		var flags:Int = data.get(p++);
		var payload:Bytes = data.length > p ? data.sub(p, data.length - p) : Bytes.alloc(0);

		if ((flags & FLAG_LZ4) != 0 && payload.length > 0)
		{
			payload = FastCodec.decompress(payload, MAX_CHUNK_PAYLOAD_BYTES);
			if (payload == null || payload.length > MAX_CHUNK_PAYLOAD_BYTES) return;
		}
		else if ((flags & FLAG_COMPRESSED) != 0 && payload.length > 0)
		{
			try
			{
				payload = Uncompress.run(payload);
				if (payload == null || payload.length > MAX_CHUNK_PAYLOAD_BYTES) return;
			}
			catch (_:Dynamic) { return; }
		}
		else if (payload.length > MAX_CHUNK_PAYLOAD_BYTES)
		{
			return;
		}
		if (payload.length < 2) return;

		if (_downloadOpenFile != null)
		{
			try { _downloadOpenFile.close(); } catch (_:Dynamic) {}
			_downloadOpenFile = null;
			_downloadOpenIdx = -1;
		}

		var itemCount:Int = (payload.get(0) << 8) | payload.get(1);
		var rp = 2;
		var lastPath = '';
		for (_ in 0...itemCount)
		{
			if (rp + 8 > payload.length) break;
			var fileIdx:Int = readU32BE(payload, rp); rp += 4;
			var fileLen:Int = readU32BE(payload, rp); rp += 4;
			if (fileLen < 0 || rp + fileLen > payload.length) break;
			var itemBytes:Bytes = fileLen > 0 ? payload.sub(rp, fileLen) : Bytes.alloc(0);
			rp += fileLen;

			if (fileIdx < 0 || fileIdx >= _downloadManifest.length) continue;
			if (!_downloadExpectedIndices.exists(fileIdx)) continue;
			var entry = _downloadManifest[fileIdx];
			if (entry == null || !isSafeRelativePath(entry.p)) continue;
			if (_downloadBytesDone > MAX_MANIFEST_TOTAL_BYTES) break;

			var destPath = _downloadDestRoot + '/' + entry.p;
			var partPath = destPath + '.onlinepart';
			ensureParentDir(destPath);
			try
			{
				var verifyRaw:Bool = (!_downloadIsOptimized || !isMediaOptEligible(entry.p));
				if (verifyRaw && entry.s >= 0 && fileLen != entry.s)
				{
					addTransferLog('Bundle size mismatch for ${entry.p}: got=$fileLen want=${entry.s}', true);
					continue;
				}
				if (verifyRaw && entry.c != null && entry.c.length > 0)
				{
					var gotCrc = StringTools.hex(Crc32.make(itemBytes), 8).toUpperCase();
					if (gotCrc != entry.c)
					{
						addTransferLog('Bundle CRC mismatch for ${entry.p}: got=$gotCrc want=${entry.c}', true);
						continue;
					}
				}
				File.saveBytes(partPath, itemBytes);
				var renErr = atomicRenamePart(partPath, destPath);
				if (renErr != null) throw 'Failed renaming ${entry.p}: $renErr';
				var isFirstWrite:Bool = _downloadExpectedIndices.exists(fileIdx);
				if (isFirstWrite)
				{
					_downloadBytesDone += fileLen;
					_downloadSourceBytesDone += entry.s;
					_downloadWireBytesDone += fileLen;
					if (_downloadIsOptimized && fileLen < entry.s)
					{
						var lowP = entry.p.toLowerCase();
						if (lowP.endsWith('.png')) _downloadPngOptCount++;
						else if (lowP.endsWith('.ogg')) _downloadOggOptCount++;
					}
					_downloadExpectedIndices.remove(fileIdx);
					_downloadFilesDone++;
				}
				if (_downloadIsOptimized && entry.c != null && entry.c.length > 0)
				{
					_downloadOptCrcs.set(entry.p, (_downloadIsExtreme ? 'E:' : 'L:') + entry.c + ':' + fileLen);
					_downloadOptDirtyCount++;
				}
				if (_downloadIsTempCache && verifyRaw && entry.c != null && entry.c.length > 0)
				{
					var tagB = formatSyncMetaTag(destPath, entry.c);
					if (tagB.length > 0) { _downloadSyncMeta.set(entry.p.toLowerCase(), tagB); _downloadSyncDirtyCount++; }
				}
				lastPath = entry.p;
				if (onGuestFileReceived != null)
				{
					var cb = onGuestFileReceived;
					var dPath = destPath;
					var rPath = entry.p;
					OnlineManager.runOnMain(function()
					{
						try { cb(dPath, rPath); } catch (_:Dynamic) {}
					});
				}
			}
			catch (e:Dynamic)
			{
				trace('[OnlineModSync] Failed writing bundled file ${entry.p}: $e');
			}
		}

		if (_downloadIsOptimized && _downloadOptDirtyCount > 0 && (_downloadOptDirtyCount >= 6 || (Sys.time() - _downloadLastOptSaveAt) >= 1.2))
		{
			_downloadOptDirtyCount = 0;
			_downloadLastOptSaveAt = Sys.time();
			saveOptCrcIndex(_downloadDestRoot, _downloadOptCrcs);
		}
		if (_downloadIsTempCache && _downloadSyncDirtyCount > 0 && (_downloadSyncDirtyCount >= 12 || (Sys.time() - _downloadLastSyncSaveAt) >= 1.5))
		{
			_downloadSyncDirtyCount = 0;
			_downloadLastSyncSaveAt = Sys.time();
			saveSyncMetaIndex(_downloadDestRoot, _downloadSyncMeta);
		}
		_downloadChunkCount++;

		var nowT = Sys.time();
		var curSrcDlDone:Float = _downloadSourceBytesDone;
		var effDlDone:Float = (curSrcDlDone > _downloadBytesDone) ? curSrcDlDone : _downloadBytesDone;
		var dt = Math.max(0.05, nowT - _downloadStartTime);
		if (_downloadLastSpeedTime <= 0.0)
		{
			_downloadLastSpeedTime = nowT;
			_downloadLastSpeedBytes = effDlDone;
			_downloadEwmaSpeedBps = 0.0;
		}
		else if (nowT - _downloadLastSpeedTime >= 0.25)
		{
			var instBps = Math.max(0.0, effDlDone - _downloadLastSpeedBytes) / (nowT - _downloadLastSpeedTime);
			_downloadEwmaSpeedBps = (_downloadEwmaSpeedBps <= 1.0) ? instBps : (_downloadEwmaSpeedBps * 0.65 + instBps * 0.35);
			_downloadLastSpeedTime = nowT;
			_downloadLastSpeedBytes = effDlDone;
		}
		var repDlSpeed:Float = (_downloadEwmaSpeedBps > 512.0) ? _downloadEwmaSpeedBps : (effDlDone / dt);
		var pct:Int = if (_downloadManifestTotalBytes > 0)
			Std.int(Math.min(100, Math.round(((_downloadResumeBaseBytes + effDlDone) / _downloadManifestTotalBytes) * 100)))
		else if (_downloadTotalBytes > 0)
			Std.int(Math.min(100, Math.round((effDlDone / _downloadTotalBytes) * 100)))
		else if (_downloadTotalFiles > 0)
			Std.int(Math.min(100, Math.round((_downloadFilesDone / _downloadTotalFiles) * 100)))
		else
			100;
		if (pct > _downloadMaxPercent) _downloadMaxPercent = pct;
		else pct = _downloadMaxPercent;

		_progMutex.acquire();
		progress.filesDone = _downloadFilesDone;
		progress.bytesDone = _downloadBytesDone;
		progress.sourceBytesDone = curSrcDlDone;
		progress.wireBytesDone = _downloadWireBytesDone;
		progress.pngOptCount = _downloadPngOptCount;
		progress.oggOptCount = _downloadOggOptCount;
		if (progress.transport != 'DROP' || progress.speedBps <= 512.0)
			progress.speedBps = repDlSpeed;
		if (lastPath.length > 0) progress.currentFile = lastPath;
		progress.percent = pct;
		_progMutex.release();

		var allFilesDoneNow = (_downloadFilesDone >= _downloadTotalFiles);
		_downloadLastAckStamp = nowT;
		if (sendAckFn != null)
		{
			var ackTid = effTid;
			var ackSeq = seq;
			var ackBytes = _downloadBytesDone;
			var ackPct = pct;
			OnlineManager.runOnMain(function() sendAckFn(ackTid, ackSeq, ackBytes, ackPct));
		}
		if (allFilesDoneNow)
			finishGuestDownload(effTid, onAllComplete);
	}

	static function processGuestBinaryChunkOnWorker(data:Bytes, sendAckFn:String->Int->Int->Int->Void, onAllComplete:String->Void)
	{
		if (data == null || data.length < 8) return;
		if (data.get(0) == MAGIC_MOD_BUNDLE)
		{
			processGuestBinaryBundleOnWorker(data, sendAckFn, onAllComplete);
			return;
		}
		if (data.length < 20 || data.get(0) != MAGIC_MOD_CHUNK) return;
		var tidLen:Int = data.get(1);
		if (tidLen <= 0 || 2 + tidLen + 17 > data.length) return;
		var tid:String = data.getString(2, tidLen);
		var effTid:String = matchesActiveDownloadTid(tid);
		if (effTid.length == 0) return;

		var p:Int = 2 + tidLen;
		var seq:Int = readU32BE(data, p); p += 4;
		var fileIdx:Int = readU32BE(data, p); p += 4;
		var offset:Int = readU32BE(data, p); p += 4;
		var fileTotalSize:Int = readU32BE(data, p); p += 4;
		var flags:Int = data.get(p++);
		var payload:Bytes = data.length > p ? data.sub(p, data.length - p) : Bytes.alloc(0);

		if (fileIdx < 0 || fileIdx >= _downloadManifest.length) return;
		if (!_downloadExpectedIndices.exists(fileIdx)) return;
		var entry = _downloadManifest[fileIdx];
		if (entry == null || !isSafeRelativePath(entry.p)) return;
		if (fileTotalSize < 0 || fileTotalSize > MAX_SINGLE_FILE_BYTES) return;
		if (offset < 0 || offset > MAX_SINGLE_FILE_BYTES) return;
		if (_downloadBytesDone > MAX_MANIFEST_TOTAL_BYTES) return;

		if ((flags & FLAG_LZ4) != 0 && payload.length > 0)
		{
			payload = FastCodec.decompress(payload, MAX_CHUNK_PAYLOAD_BYTES);
			if (payload == null || payload.length > MAX_CHUNK_PAYLOAD_BYTES) return;
		}
		else if ((flags & FLAG_COMPRESSED) != 0 && payload.length > 0)
		{
			try
			{
				payload = Uncompress.run(payload);
				if (payload == null || payload.length > MAX_CHUNK_PAYLOAD_BYTES) return;
			}
			catch (_:Dynamic) { return; }
		}
		else if (payload.length > MAX_CHUNK_PAYLOAD_BYTES)
		{
			return;
		}

		var destPath = _downloadDestRoot + '/' + entry.p;
		var partPath = destPath + '.onlinepart';
		ensureParentDir(destPath);

		try
		{
			if (offset == 0 || _downloadOpenFile == null || _downloadOpenIdx != fileIdx)
			{
				if (_downloadOpenFile != null)
				{
					try { _downloadOpenFile.close(); } catch (_:Dynamic) {}
					_downloadOpenFile = null;
					_downloadOpenIdx = -1;
				}
				_downloadOpenFile = (offset == 0) ? File.write(partPath, true) : File.append(partPath, true);
				_downloadOpenIdx = fileIdx;
				_downloadCurFileBytes = (offset == 0) ? 0 : offset;
			}
			if (payload.length > 0)
			{
				_downloadOpenFile.writeFullBytes(payload, 0, payload.length);
				_downloadCurFileBytes += payload.length;
			}

			_downloadBytesDone += payload.length;
			_downloadChunkCount++;

			var isEof = (flags & FLAG_EOF) != 0;
			if (isEof)
			{
				if (_downloadOpenFile != null)
				{
					try { _downloadOpenFile.close(); } catch (_:Dynamic) {}
					_downloadOpenFile = null;
					_downloadOpenIdx = -1;
				}
				var finalSz:Int = (_downloadCurFileBytes > 0 || fileTotalSize == 0) ? _downloadCurFileBytes : fileTotalSize;
				var verifyRawC:Bool = (!_downloadIsOptimized || !isMediaOptEligible(entry.p));
				if (verifyRawC)
				{
					var partSz:Int = finalSz;
					try { partSz = FileSystem.stat(partPath).size; } catch (_:Dynamic) {}
					var okSizeC = (entry.s < 0 || partSz == entry.s);
					var okCrcC = okSizeC && (entry.c == null || entry.c.length == 0 || computeFileCrc(partPath) == entry.c);
					if (!okCrcC && entry.c != null && entry.c.length > 0 && isTextLikeFile(entry.p))
						okCrcC = matchesTextNormalizedCrc(partPath, entry.s, entry.c);
					if (!okCrcC)
					{
						try { FileSystem.deleteFile(partPath); } catch (_:Dynamic) {}
						_downloadCurFileBytes = 0;
						addTransferLog('Chunk verify failed for ${entry.p}: sz=$partSz want=${entry.s}', true);
						return;
					}
					finalSz = partSz;
				}
				var renErrC = atomicRenamePart(partPath, destPath);
				if (renErrC != null)
					throw 'Failed renaming ${entry.p}: $renErrC';
				_downloadCurFileBytes = 0;
				var isFirstChunkedWrite:Bool = _downloadExpectedIndices.exists(fileIdx);
				if (isFirstChunkedWrite)
				{
					_downloadSourceBytesDone += entry.s;
					_downloadWireBytesDone += finalSz;
					if (_downloadIsOptimized && finalSz < entry.s)
					{
						var lowP = entry.p.toLowerCase();
						if (lowP.endsWith('.png')) _downloadPngOptCount++;
						else if (lowP.endsWith('.ogg')) _downloadOggOptCount++;
					}
					_downloadExpectedIndices.remove(fileIdx);
					_downloadFilesDone++;
				}
				if (_downloadIsOptimized && entry.c != null && entry.c.length > 0)
				{
					_downloadOptCrcs.set(entry.p, (_downloadIsExtreme ? 'E:' : 'L:') + entry.c + ':' + finalSz);
					_downloadOptDirtyCount++;
					if (_downloadOptDirtyCount >= 6 || (Sys.time() - _downloadLastOptSaveAt) >= 1.2)
					{
						_downloadOptDirtyCount = 0;
						_downloadLastOptSaveAt = Sys.time();
						saveOptCrcIndex(_downloadDestRoot, _downloadOptCrcs);
					}
				}
				if (_downloadIsTempCache && verifyRawC && entry.c != null && entry.c.length > 0)
				{
					var tagC = formatSyncMetaTag(destPath, entry.c);
					if (tagC.length > 0)
					{
						_downloadSyncMeta.set(entry.p.toLowerCase(), tagC);
						_downloadSyncDirtyCount++;
						if (_downloadSyncDirtyCount >= 12 || (Sys.time() - _downloadLastSyncSaveAt) >= 1.5)
						{
							_downloadSyncDirtyCount = 0;
							_downloadLastSyncSaveAt = Sys.time();
							saveSyncMetaIndex(_downloadDestRoot, _downloadSyncMeta);
						}
					}
				}

				if (onGuestFileReceived != null)
				{
					var cb = onGuestFileReceived;
					var dPath = destPath;
					var rPath = entry.p;
					OnlineManager.runOnMain(function()
					{
						try { cb(dPath, rPath); } catch (_:Dynamic) {}
					});
				}
			}

			var nowT = Sys.time();
			var partialSrcBytes:Float = (!isEof && fileTotalSize > 0 && entry != null && entry.s > 0)
				? (entry.s * Math.min(0.99, Math.max(0.0, (offset + payload.length) / fileTotalSize)))
				: 0.0;
			var curSrcDlDone:Float = _downloadSourceBytesDone + partialSrcBytes;
			var effDlDone:Float = (curSrcDlDone > _downloadBytesDone) ? curSrcDlDone : _downloadBytesDone;
			var dt = Math.max(0.05, nowT - _downloadStartTime);
			if (_downloadLastSpeedTime <= 0.0)
			{
				_downloadLastSpeedTime = nowT;
				_downloadLastSpeedBytes = effDlDone;
				_downloadEwmaSpeedBps = 0.0;
			}
			else if (nowT - _downloadLastSpeedTime >= 0.25)
			{
				var instBps = Math.max(0.0, effDlDone - _downloadLastSpeedBytes) / (nowT - _downloadLastSpeedTime);
				_downloadEwmaSpeedBps = (_downloadEwmaSpeedBps <= 1.0) ? instBps : (_downloadEwmaSpeedBps * 0.65 + instBps * 0.35);
				_downloadLastSpeedTime = nowT;
				_downloadLastSpeedBytes = effDlDone;
			}
			var repDlSpeed:Float = (_downloadEwmaSpeedBps > 512.0) ? _downloadEwmaSpeedBps : (effDlDone / dt);
			var pct:Int = if (_downloadManifestTotalBytes > 0)
				Std.int(Math.min(100, Math.round(((_downloadResumeBaseBytes + effDlDone) / _downloadManifestTotalBytes) * 100)))
			else if (_downloadTotalBytes > 0)
				Std.int(Math.min(100, Math.round((effDlDone / _downloadTotalBytes) * 100)))
			else if (_downloadTotalFiles > 0)
				Std.int(Math.min(100, Math.round((_downloadFilesDone / _downloadTotalFiles) * 100)))
			else
				100;
			if (pct > _downloadMaxPercent) _downloadMaxPercent = pct;
			else pct = _downloadMaxPercent;

			_progMutex.acquire();
			progress.filesDone = _downloadFilesDone;
			progress.bytesDone = _downloadBytesDone;
			progress.sourceBytesDone = curSrcDlDone;
			progress.wireBytesDone = _downloadWireBytesDone;
			progress.pngOptCount = _downloadPngOptCount;
			progress.oggOptCount = _downloadOggOptCount;
			if (progress.transport != 'DROP' || progress.speedBps <= 512.0)
				progress.speedBps = repDlSpeed;
			progress.currentFile = entry.p;
			progress.percent = pct;
			_progMutex.release();

			var nowAckT = Sys.time();
			var ackEvery:Int = OnlineManager.isLanMode ? 8 : 6;
			var allFilesDoneNow = (_downloadFilesDone >= _downloadTotalFiles);
			if (allFilesDoneNow || (_downloadChunkCount % ackEvery == 0) || (isEof && (nowAckT - _downloadLastAckStamp) >= 0.12))
			{
				_downloadLastAckStamp = nowAckT;
				if (sendAckFn != null)
				{
					var ackTid = effTid;
					var ackSeq = seq;
					var ackBytes = _downloadBytesDone;
					var ackPct = pct;
					OnlineManager.runOnMain(function() sendAckFn(ackTid, ackSeq, ackBytes, ackPct));
				}
			}

			if (allFilesDoneNow)
				finishGuestDownload(effTid, onAllComplete);
		}
		catch (e:Dynamic)
		{
			var errLine = 'Failed writing chunk for ${entry.p}: $e';
			trace('[OnlineModSync] ' + errLine);
			addTransferLog(errLine, true);
		}
	}

	public static function onGuestUploadDoneNotice(transferId:String, onAllComplete:String->Void)
	{
		ensureDownloadWorkerStarted();
		var pushedDone = false;
		_dlMutex.acquire();
		var curGen = _dlGen;
		if (transferId == _activeDownloadId)
		{
			_dlQueue.push({kind: 1, gen: curGen, data: null, tid: transferId, sendAck: null, onAllComplete: onAllComplete});
			pushedDone = true;
		}
		_dlMutex.release();
		if (pushedDone) _dlLock.release();
	}

	static function finishGuestDownload(tid:String, onAllComplete:String->Void)
	{
		if (tid != _activeDownloadId) return;
		var installedMod = _downloadModFolder;
		var wasTemp = _downloadIsTempCache;
		var wasOpt = _downloadIsOptimized;
		var root = _downloadDestRoot;

		if (wasOpt && root.length > 0 && _downloadOptCrcs.keys().hasNext())
			saveOptCrcIndex(root, _downloadOptCrcs);
		if (wasTemp && root.length > 0 && _downloadSyncMeta.keys().hasNext())
			saveSyncMetaIndex(root, _downloadSyncMeta);

		if (_downloadOpenFile != null)
		{
			try { _downloadOpenFile.close(); } catch (_:Dynamic) {}
			_downloadOpenFile = null;
			_downloadOpenIdx = -1;
		}
		var remCount = 0;
		var remSamples:Array<String> = [];
		for (missIdx in _downloadExpectedIndices.keys())
		{
			remCount++;
			if (remSamples.length < 3 && missIdx >= 0 && missIdx < _downloadManifest.length && _downloadManifest[missIdx] != null)
				remSamples.push(_downloadManifest[missIdx].p);
		}
		lastDownloadMissingCount = remCount;
		lastDownloadSampleMissing = remSamples.join(', ');

		_dlMutex.acquire();
		if (_activeDownloadId == tid) { _activeDownloadId = ''; _downloadAcceptedSrcTid = ''; }
		_dlMutex.release();
		_downloadExpectedIndices.clear();
		_downloadManifest = [];
		_downloadOptCrcs.clear();
		_downloadSyncMeta.clear();

		_progMutex.acquire();
		progress = makeEmptyProgress();
		_progMutex.release();

		// Full Mod installs permanently into mods/ and registers in modsList.txt;
		// lite sync lives in modsCache/ without cluttering mods/
		if (wasTemp)
			touchModCache(installedMod);

		OnlineManager.runOnMain(function()
		{
			if (!wasTemp)
				ensureModRegisteredAndEnabled(installedMod);
			try { backend.CNECompact.clearMissingCaches(); } catch (_:Dynamic) {}
			try { backend.Paths.clearModPathCaches(); } catch (_:Dynamic) {}
			if (onAllComplete != null) onAllComplete(tid);
		});
	}

	public static function ensureModRegisteredAndEnabled(modFolder:String)
	{
		var safeMod = sanitizeModFolder(modFolder);
		if (safeMod.length == 0) return;

		if (safeMod == BASE_ONLINE_MOD_FOLDER)
		{
			try
			{
				var packPath = mobile.StorageUtil.getModsDirectory() + safeMod + '/pack.json';
				if (!FileSystem.exists(packPath))
				{
					ensureParentDir(packPath);
					File.saveContent(packPath, '{"name":"Base Game (Online Sync)","description":"Base-game songs synced from FULL hosts during Uli Online matches.","restart":false,"runsGlobally":false,"color":[39,122,247]}');
				}
			}
			catch (_:Dynamic) {}
		}

		try
		{
			var listPath = mobile.StorageUtil.getModsListPath();
			var lines:Array<String> = [];
			var found = false;
			if (FileSystem.exists(listPath))
			{
				for (line in File.getContent(listPath).split('\n'))
				{
					var trimmed = line.trim();
					if (trimmed.length == 0) continue;
					var parts = trimmed.split('|');
					if (parts[0] == safeMod)
					{
						lines.push(safeMod + '|1');
						found = true;
					}
					else
						lines.push(trimmed);
				}
			}
			if (!found) lines.push(safeMod + '|1');
			File.saveContent(listPath, lines.join('\n'));
			backend.Mods.updatedOnState = false;
			backend.Mods.parseList();
			backend.Mods.pushGlobalMods();
			states.FreeplayCategoryState.invalidateCache();
			online.substates.OnlineCharacterSelectSubState.invalidateCache();
			online.OnlineCharPreviewUtil.invalidateSkinSourceCache();
		}
		catch (e:Dynamic)
		{
			trace('[OnlineModSync] Could not update modsList.txt: $e');
		}
	}

	static function ensureParentDir(filePath:String)
	{
		var norm = filePath.replace('\\', '/');
		var lastSlash = norm.lastIndexOf('/');
		if (lastSlash <= 0) return;
		var dir = norm.substr(0, lastSlash);
		if (FileSystem.exists(dir)) return;

		var parts = dir.split('/');
		var cur = norm.startsWith('/') ? '/' : '';
		for (part in parts)
		{
			if (part.length == 0) continue;
			cur = (cur.length == 0 || cur == '/') ? (cur + part) : (cur + '/' + part);
			if (cur.length == 2 && cur.charAt(1) == ':') continue;
			if (!FileSystem.exists(cur))
			{
				try { FileSystem.createDirectory(cur); } catch (_:Dynamic) {}
			}
		}
	}
	#end
}
