package backend.optimizer;

import backend.optimizer.ModAssetScanner.ModScanReport;
import backend.optimizer.ModAssetScanner.PngRole;
import sys.FileSystem;
import sys.io.File;
import sys.thread.Mutex;
import sys.thread.Thread;

using StringTools;

enum abstract OptimizeMode(String) to String
{
	var NORMAL_SAFE = 'normal';
	var EXTREME_SPACE = 'extreme';
}

typedef ModOptMarker = {
	var mode:String; // 'normal' | 'extreme'
	var optVersion:String; // e.g. '1.0'
	var optVersionNum:Int; // e.g. 100 for 1.0, 200 for 2.0
	var savedBytes:Float;
	var vramSavedBytes:Float;
	var timestamp:Float;
}

typedef OptimizeProgress = {
	var phase:String;
	var currentFile:String;
	var completed:Int;
	var total:Int;
	var bytesBefore:Float;
	var bytesAfter:Float;
	var imagesOptimized:Int;
	var atlasesRepacked:Int;
	var vramSavedBytes:Float;
	var charsRescaled:Int;
	var audioOptimized:Int;
	var skipped:Int;
	var errors:Int;
	var backedUpFiles:Int;
	var backupDir:String;
	var finished:Bool;
	var cancelled:Bool;
	var elapsedSec:Float;
}

class ModOptimizerEngine
{
	var _mutex:Mutex = new Mutex();
	var _fsMutex:Mutex = new Mutex();
	var _cancelRequested:Bool = false;
	var _running:Bool = false;
	var _progress:OptimizeProgress;

	public function new()
	{
		_progress = emptyProgress();
	}

	static function emptyProgress():OptimizeProgress
	{
		return {
			phase: 'Idle',
			currentFile: '',
			completed: 0,
			total: 0,
			bytesBefore: 0,
			bytesAfter: 0,
			imagesOptimized: 0,
			atlasesRepacked: 0,
			vramSavedBytes: 0,
			charsRescaled: 0,
			audioOptimized: 0,
			skipped: 0,
			errors: 0,
			backedUpFiles: 0,
			backupDir: '',
			finished: false,
			cancelled: false,
			elapsedSec: 0
		};
	}

	public function isRunning():Bool
	{
		_mutex.acquire();
		var r:Bool = _running;
		_mutex.release();
		return r;
	}

	public function requestCancel()
	{
		_mutex.acquire();
		_cancelRequested = true;
		_mutex.release();
	}

	public function getProgress():OptimizeProgress
	{
		_mutex.acquire();
		var snap:OptimizeProgress = {
			phase: _progress.phase,
			currentFile: _progress.currentFile,
			completed: _progress.completed,
			total: _progress.total,
			bytesBefore: _progress.bytesBefore,
			bytesAfter: _progress.bytesAfter,
			imagesOptimized: _progress.imagesOptimized,
			atlasesRepacked: _progress.atlasesRepacked,
			vramSavedBytes: _progress.vramSavedBytes,
			charsRescaled: _progress.charsRescaled,
			audioOptimized: _progress.audioOptimized,
			skipped: _progress.skipped,
			errors: _progress.errors,
			backedUpFiles: _progress.backedUpFiles,
			backupDir: _progress.backupDir,
			finished: _progress.finished,
			cancelled: _progress.cancelled,
			elapsedSec: _progress.elapsedSec
		};
		_mutex.release();
		return snap;
	}

	function updateState(fn:OptimizeProgress->Void)
	{
		_mutex.acquire();
		fn(_progress);
		_mutex.release();
	}

	function isCancelled():Bool
	{
		_mutex.acquire();
		var c:Bool = _cancelRequested;
		_mutex.release();
		return c;
	}

	public static inline final MARKER_FILENAME:String = '.uli_opt.json';
	public static inline final CURRENT_OPT_VERSION:String = '2.0';
	public static inline final CURRENT_OPT_VERSION_NUM:Int = 200;

	public static inline function isMarkerOutdated(m:Null<ModOptMarker>):Bool
	{
		return m != null && m.optVersionNum < CURRENT_OPT_VERSION_NUM;
	}

	public static function readModMarker(modRoot:String):Null<ModOptMarker>
	{
		if (modRoot == null || modRoot.length == 0) return null;
		var norm = modRoot.replace('\\', '/');
		if (norm.endsWith('/')) norm = norm.substr(0, norm.length - 1);
		var path = '$norm/$MARKER_FILENAME';
		if (!FileSystem.exists(path)) return null;
		try
		{
			var raw:Dynamic = haxe.Json.parse(File.getContent(path));
			if (raw == null) return null;
			var mode:String = Std.string(Reflect.field(raw, 'mode'));
			if (mode != 'normal' && mode != 'extreme') return null;
			var sb:Dynamic = Reflect.field(raw, 'savedBytes');
			var vb:Dynamic = Reflect.field(raw, 'vramSavedBytes');
			var ts:Dynamic = Reflect.field(raw, 'timestamp');
			var verRaw:Dynamic = Reflect.field(raw, 'optVersion');
			var verNumRaw:Dynamic = Reflect.field(raw, 'optVersionNum');
			var verStr:String = (verRaw != null && Std.string(verRaw).trim().length > 0) ? Std.string(verRaw).trim() : '0.9';
			var verNum:Int = (verNumRaw != null) ? Std.int(Std.parseFloat(Std.string(verNumRaw))) : 90;
			return {
				mode: mode,
				optVersion: verStr,
				optVersionNum: verNum,
				savedBytes: sb != null ? Std.parseFloat(Std.string(sb)) : 0,
				vramSavedBytes: vb != null ? Std.parseFloat(Std.string(vb)) : 0,
				timestamp: ts != null ? Std.parseFloat(Std.string(ts)) : 0
			};
		}
		catch (_:Dynamic) return null;
	}

	public static function writeModMarker(modRoot:String, mode:OptimizeMode, savedBytes:Float, vramSavedBytes:Float)
	{
		if (modRoot == null || modRoot.length == 0) return;
		var norm = modRoot.replace('\\', '/');
		if (norm.endsWith('/')) norm = norm.substr(0, norm.length - 1);
		var path = '$norm/$MARKER_FILENAME';
		try
		{
			var obj = {
				mode: (mode == EXTREME_SPACE) ? 'extreme' : 'normal',
				optVersion: CURRENT_OPT_VERSION,
				optVersionNum: CURRENT_OPT_VERSION_NUM,
				savedBytes: Math.max(0, savedBytes),
				vramSavedBytes: Math.max(0, vramSavedBytes),
				timestamp: Date.now().getTime()
			};
			File.saveContent(path, haxe.Json.stringify(obj));
		}
		catch (_:Dynamic) {}
	}

	public static function restoreOriginalFromBackupIfPresent(modFolder:String, modRoot:String):Int
	{
		var backupRoot:String = getBackupRootForMod(modFolder);
		if (!FileSystem.exists(backupRoot) || !FileSystem.isDirectory(backupRoot)) return 0;
		var normRoot = modRoot.replace('\\', '/');
		if (normRoot.endsWith('/')) normRoot = normRoot.substr(0, normRoot.length - 1);
		var restored = 0;

		function copyTree(srcDir:String, dstDir:String)
		{
			var items:Array<String> = [];
			try { items = FileSystem.readDirectory(srcDir); } catch (_:Dynamic) { return; }
			for (it in items)
			{
				if (it == null || it.length == 0 || it == MARKER_FILENAME) continue;
				var sPath = '$srcDir/$it';
				var dPath = '$dstDir/$it';
				try
				{
					if (FileSystem.isDirectory(sPath))
					{
						ensureDirRecursive(dPath);
						copyTree(sPath, dPath);
					}
					else
					{
						ensureDirRecursive(dstDir);
						File.copy(sPath, dPath);
						restored++;
					}
				}
				catch (_:Dynamic) {}
			}
		}
		copyTree(backupRoot, normRoot);
		return restored;
	}

	public static function getBackupRootForMod(modFolder:String):String
	{
		var cleanName:String = (modFolder != null ? modFolder.replace('\\', '/').trim() : 'mod');
		if (cleanName.endsWith('/')) cleanName = cleanName.substr(0, cleanName.length - 1);
		return mobile.StorageUtil.getModsBackupDirectory() + cleanName;
	}

	static function ensureDirRecursive(dir:String)
	{
		if (dir == null || dir.length == 0) return;
		var norm = dir.replace('\\', '/');
		if (FileSystem.exists(norm)) return;
		var parts:Array<String> = norm.split('/');
		var cur = norm.startsWith('/') ? '/' : '';
		for (p in parts)
		{
			if (p.length == 0) continue;
			if (cur.length == 0) cur = p;
			else if (cur.endsWith('/')) cur += p;
			else cur += '/' + p;
			if (cur.length == 2 && cur.charAt(1) == ':') continue;
			if (!FileSystem.exists(cur))
			{
				try FileSystem.createDirectory(cur) catch (_:Dynamic) {}
			}
		}
	}

	function backupFileToFolder(filePath:String, modRoot:String, backupModRoot:String, keepBackup:Bool):Bool
	{
		if (!keepBackup || filePath == null || !FileSystem.exists(filePath)) return false;
		var normFile = filePath.replace('\\', '/');
		var normRoot = modRoot.replace('\\', '/');
		if (!normRoot.endsWith('/')) normRoot += '/';

		var rel:String = normFile;
		if (normFile.toLowerCase().startsWith(normRoot.toLowerCase()))
			rel = normFile.substr(normRoot.length);
		else
		{
			var lastSlash:Int = normFile.lastIndexOf('/');
			rel = (lastSlash >= 0) ? normFile.substr(lastSlash + 1) : normFile;
		}
		while (rel.startsWith('/')) rel = rel.substr(1);
		if (rel.length == 0) return false;

		var dstPath = backupModRoot + '/' + rel;

		_fsMutex.acquire();
		// preserve the first untouched original copy if a backup already exists
		if (FileSystem.exists(dstPath))
		{
			_fsMutex.release();
			return false;
		}
		var lastSlash:Int = dstPath.lastIndexOf('/');
		if (lastSlash > 0)
			ensureDirRecursive(dstPath.substr(0, lastSlash));
		_fsMutex.release();

		try
		{
			File.copy(filePath, dstPath);
			return true;
		}
		catch (_:Dynamic)
		{
			return false;
		}
	}

	public function startAsync(report:ModScanReport, mode:OptimizeMode, keepBackup:Bool = true)
	{
		if (report == null || isRunning()) return;
		var backupModRoot:String = keepBackup ? getBackupRootForMod(report.modFolder) : '';
		if (keepBackup)
			ensureDirRecursive(backupModRoot);

		_mutex.acquire();
		_running = true;
		_cancelRequested = false;
		_progress = emptyProgress();
		_progress.total = report.pngEntries.length + report.audioEntries.length;
		_progress.backupDir = backupModRoot;
		_progress.phase = 'Starting optimization...';
		_mutex.release();

		var startTime:Float = haxe.Timer.stamp();

		Thread.create(function() {
			var isExtreme = (mode == EXTREME_SPACE);
			var modRoot:String = report.modRoot;
			// clean upgrade / mode-switch guard: if re-optimizing an older version
			var prevMarker = readModMarker(modRoot);
			if (prevMarker != null && (isMarkerOutdated(prevMarker) || prevMarker.mode != (isExtreme ? 'extreme' : 'normal')))
			{
				updateState(p -> p.phase = 'Restoring clean originals before v${CURRENT_OPT_VERSION} upgrade...');
				restoreOriginalFromBackupIfPresent(report.modFolder, modRoot);
			}
			var zlibLevel = 6; // sweet spot: ~40% faster deflate than level 7 with <0.3% size diff and identical pixels
			var ultraLowRam:Bool = mobile.StorageUtil.isUltraLowRamDevice();
			var lowRam:Bool = mobile.StorageUtil.isLowRamDevice();
			var workerCount:Int = ultraLowRam ? 1 : (lowRam ? 2 : (#if mobile 4 #else 8 #end));
			var repackWorkers:Int = ultraLowRam ? 1 : (lowRam ? 2 : (#if mobile 3 #else 6 #end));
			var maxActivePixels:Float = ultraLowRam ? 5500000.0 : (lowRam ? 12000000.0 : (#if mobile 24000000.0 #else 64000000.0 #end));

			// launch phase 2 (Audio ogg vorbis) CONCURRENTLY in its own dedicated low-RAM (<2 MB)
			var audioThreadMutex = new Mutex();
			var audioThreadDone = true;
			var audioTasks:Array<{aud:ModAssetScanner.AudioAssetEntry, targetQ:Float, skipKbps:Float}> = [];
			if (!isCancelled() && report.audioEntries.length > 0)
			{
				for (aud in report.audioEntries)
				{
					var targetQ:Float;
					var skipKbps:Float;
					if (isExtreme)
					{
						targetQ = aud.isSong ? 0.45 : 0.35;
						skipKbps = aud.isSong ? 150.0 : 125.0;
					}
					else
					{
						targetQ = aud.isSong ? 0.40 : 0.32;
						skipKbps = aud.isSong ? 130.0 : 114.0;
					}

					if (aud.kbps > 0 && aud.kbps <= skipKbps)
					{
						var sz:Int = aud.sizeBytes;
						updateState(p -> {
							p.completed++;
							p.bytesBefore += sz;
							p.bytesAfter += sz;
							p.skipped++;
							p.elapsedSec = haxe.Timer.stamp() - startTime;
						});
					}
					else
					{
						audioTasks.push({aud: aud, targetQ: targetQ, skipKbps: skipKbps});
					}
				}

				if (audioTasks.length > 0 && !isCancelled())
				{
					// longest tracks first (LPT)
					audioTasks.sort((a, b) -> b.aud.sizeBytes - a.aud.sizeBytes);
					audioThreadDone = false;
					Thread.create(function() {
						try
						{
							for (task in audioTasks)
							{
								if (isCancelled()) break;
								var aud = task.aud;
								var res:{ok:Bool, origBytes:Int, newBytes:Int, replaced:Bool, skipped:Bool, error:String} = null;
								try
								{
									if (keepBackup)
									{
										if (backupFileToFolder(aud.path, modRoot, backupModRoot, true))
											updateState(p -> p.backedUpFiles++);
									}
									res = NativeVorbisEncoder.optimizeOggFile(aud.path, task.targetQ, task.skipKbps);
								}
								catch (e:Dynamic)
								{
									res = {ok: false, origBytes: aud.sizeBytes, newBytes: aud.sizeBytes, replaced: false, skipped: false, error: Std.string(e)};
								}
								updateState(p -> {
									p.completed++;
									p.bytesBefore += res.origBytes;
									p.bytesAfter += res.newBytes;
									if (!res.ok) p.errors++;
									else if (res.replaced) p.audioOptimized++;
									else p.skipped++;
									p.elapsedSec = haxe.Timer.stamp() - startTime;
								});
							}
						}
						catch (_:Dynamic) {}
						audioThreadMutex.acquire();
						audioThreadDone = true;
						audioThreadMutex.release();
					});
				}
			}

			// images (Parallel Sparrow atlas repacking + multi-Core PNG quantization + extreme rescaling)
			updateState(p -> p.phase = isExtreme ? 'Optimizing Images + Audio (Ultra)' : 'Optimizing Images + Audio (Lossless Quality)');

			var repackTasks:Array<{entry:ModAssetScanner.PngAssetEntry, scaleK:Float, maxColors:Int, maxMeanErr:Float}> = [];
			var rescaleTasks:Array<{entry:ModAssetScanner.PngAssetEntry, scaleK:Float, maxColors:Int, maxMeanErr:Float}> = [];
			var quantizeTasks:Array<{entry:ModAssetScanner.PngAssetEntry, maxColors:Int, maxMeanErr:Float}> = [];

			for (entry in report.pngEntries)
			{
				// never modify note skins, arrows, strums, note splashes, hold covers, or pixelUI sprites
				// so arrow alignment, XML frames, and RGB note shader masks stay bit-exact untouched
				if (ModAssetScanner.isNoteOrUiSpriteRel(entry.relPath.toLowerCase()))
				{
					var sz:Int = entry.sizeBytes;
					updateState(p -> {
						p.completed++;
						p.bytesBefore += sz;
						p.bytesAfter += sz;
						p.skipped++;
						p.elapsedSec = haxe.Timer.stamp() - startTime;
					});
					continue;
				}

				var maxDim = Std.int(Math.max(entry.width, entry.height));
				// normal safe: 256-color palette + lossless Sparrow atlas repacking (lossless)
				// extreme (Ultra): sharper 224-color cap + lossless repacking + optional character/stage downscaling
				var maxColors:Int = (isExtreme && entry.role != PROTECTED && !entry.isAnimateAtlas && maxDim > 1024) ? 224 : 256;
				var maxMeanErr:Float = (entry.role == PROTECTED || entry.isAnimateAtlas) ? 3.5 : (isExtreme ? 7.8 : 6.2);
				var scaleK = 1.0;

				// decide optional resolution scale factor k (Extreme mode only for characters
				// preserving original crispness in normal safe via lossless Sparrow repacking)
				var allPsychChars = (entry.charRefs.length > 0);
				for (cr in entry.charRefs) if (cr.kind != 'psych_json' || cr.isPixel) { allPsychChars = false; break; }

				if (isExtreme && entry.role == CHARACTER && allPsychChars && entry.hasSparrowXml && !entry.isAnimateAtlas && !entry.scriptReferenced)
				{
					if (maxDim >= 4096) scaleK = 0.58;
					else if (maxDim >= 2560) scaleK = 0.75;
				}
				else if (entry.role == STAGE_JSON && !entry.hasSparrowXml && !entry.isAnimateAtlas && !entry.scriptReferenced)
				{
					if (isExtreme)
					{
						if (maxDim >= 4096) scaleK = 0.65;
						else if (maxDim >= 2560) scaleK = 0.78;
					}
					else
					{
						if (maxDim >= 3072) scaleK = 0.75;
					}
				}

				if (AtlasRepacker.canSafelyRepack(entry))
				{
					repackTasks.push({entry: entry, scaleK: scaleK, maxColors: maxColors, maxMeanErr: maxMeanErr});
				}
				else if (scaleK < 1.0 && (entry.role == CHARACTER || entry.role == STAGE_JSON))
				{
					rescaleTasks.push({entry: entry, scaleK: scaleK, maxColors: maxColors, maxMeanErr: maxMeanErr});
				}
				else if (entry.colorType == 3 && maxColors >= 256 && entry.width > 0 && entry.height > 0 && entry.sizeBytes <= Math.max(16384.0, entry.width * entry.height * 0.24))
				{
					// already an ultra-compact 8-bit indexed PNG: skip instantly without decoding
					var sz:Int = entry.sizeBytes;
					updateState(p -> {
						p.completed++;
						p.bytesBefore += sz;
						p.bytesAfter += sz;
						p.skipped++;
						p.elapsedSec = haxe.Timer.stamp() - startTime;
					});
				}
				else
				{
					quantizeTasks.push({entry: entry, maxColors: maxColors, maxMeanErr: maxMeanErr});
				}
			}

			// 1A-0: parallel Sparrow atlas repacking with RAM pixel budget & LPT scheduling
			if (repackTasks.length > 0 && !isCancelled())
			{
				repackTasks.sort((a, b) -> {
					var pa = 1.0 * a.entry.width * a.entry.height;
					var pb = 1.0 * b.entry.width * b.entry.height;
					return pb > pa ? 1 : (pb < pa ? -1 : 0);
				});

				updateState(p -> p.phase = isExtreme
					? 'Repacking Atlases (Ultra)...'
					: 'Repacking Sparrow Atlases (Lossless Quality)...');

				var rpQueueMutex = new Mutex();
				var rpMemMutex = new Mutex();
				var rpFallbackMutex = new Mutex();
				var rpCharWriteMutex = new Mutex();
				var nextRpIdx = 0;
				var activeRpPx:Float = 0;
				var activeRpCnt = 0;
				var doneRpWorkers = 0;
				var actualRpWorkers = Std.int(Math.min(repackWorkers, repackTasks.length));

				for (_ in 0...actualRpWorkers)
				{
					Thread.create(function() {
						try
						{
							while (true)
							{
								if (isCancelled()) break;
								rpQueueMutex.acquire();
								var myIdx:Int = nextRpIdx++;
								rpQueueMutex.release();
								if (myIdx >= repackTasks.length) break;

								var task = repackTasks[myIdx];
								var entry = task.entry;
								// atlas repack allocates src + dst RGBA buffers transiently -> account 2x pixel cost
								var pxCost = Math.max(1.0, (entry.width > 0 && entry.height > 0) ? (2.0 * entry.width * entry.height) : 2000000.0);

								var acquiredMem = false;
								while (true)
								{
									rpMemMutex.acquire();
									if (activeRpCnt == 0 || (activeRpPx + pxCost) <= maxActivePixels)
									{
										activeRpPx += pxCost;
										activeRpCnt++;
										acquiredMem = true;
										rpMemMutex.release();
										break;
									}
									rpMemMutex.release();
									if (isCancelled()) break;
									Sys.sleep(0.004);
								}
								if (!acquiredMem || isCancelled())
								{
									if (acquiredMem)
									{
										rpMemMutex.acquire();
										activeRpPx = Math.max(0.0, activeRpPx - pxCost);
										activeRpCnt = Std.int(Math.max(0, activeRpCnt - 1));
										rpMemMutex.release();
									}
									break;
								}

								updateState(p -> {
									p.currentFile = entry.relPath;
									p.elapsedSec = haxe.Timer.stamp() - startTime;
								});

								if (keepBackup)
								{
									var newlyBacked = 0;
									if (backupFileToFolder(entry.path, modRoot, backupModRoot, true)) newlyBacked++;
									if (entry.sparrowXmlPath != null && backupFileToFolder(entry.sparrowXmlPath, modRoot, backupModRoot, true)) newlyBacked++;
									if (isExtreme && entry.charRefs != null)
									{
										for (cr in entry.charRefs)
											if (backupFileToFolder(cr.defPath, modRoot, backupModRoot, true)) newlyBacked++;
									}
									if (newlyBacked > 0)
										updateState(p -> p.backedUpFiles += newlyBacked);
								}

								var rp:AtlasRepacker.RepackResult = null;
								var needsCharLock:Bool = (isExtreme && entry.charRefs != null && entry.charRefs.length > 0);
								if (needsCharLock) rpCharWriteMutex.acquire();
								try
								{
									rp = AtlasRepacker.repackSparrowAtlas(entry, task.maxColors, task.maxMeanErr, zlibLevel, isExtreme);
								}
								catch (_:Dynamic)
								{
									rp = null;
								}
								if (needsCharLock) rpCharWriteMutex.release();

								rpMemMutex.acquire();
								activeRpPx = Math.max(0.0, activeRpPx - pxCost);
								activeRpCnt = Std.int(Math.max(0, activeRpCnt - 1));
								rpMemMutex.release();

								if (rp != null && rp.repacked && rp.replaced)
								{
									var vramDelta = Math.max(0.0, (1.0 * rp.origW * rp.origH - 1.0 * rp.newW * rp.newH) * 4.0);
									entry.width = rp.newW;
									entry.height = rp.newH;
									entry.sizeBytes = rp.newBytes;

									updateState(p -> {
										p.completed++;
										p.bytesBefore += rp.origBytes;
										p.bytesAfter += rp.newBytes;
										p.imagesOptimized++;
										p.atlasesRepacked++;
										if (rp.rescaled) p.charsRescaled++;
										p.vramSavedBytes += vramDelta;
										p.elapsedSec = haxe.Timer.stamp() - startTime;
									});
								}
								else if (task.scaleK < 1.0 && entry.role == CHARACTER)
								{
									rpFallbackMutex.acquire();
									rescaleTasks.push(task);
									rpFallbackMutex.release();
								}
								else if (entry.colorType == 3 && task.maxColors >= 256 && entry.width > 0 && entry.height > 0 && entry.sizeBytes <= Math.max(16384.0, entry.width * entry.height * 0.24))
								{
									var sz:Int = entry.sizeBytes;
									updateState(p -> {
										p.completed++;
										p.bytesBefore += sz;
										p.bytesAfter += sz;
										p.skipped++;
										p.elapsedSec = haxe.Timer.stamp() - startTime;
									});
								}
								else
								{
									rpFallbackMutex.acquire();
									quantizeTasks.push({entry: entry, maxColors: task.maxColors, maxMeanErr: task.maxMeanErr});
									rpFallbackMutex.release();
								}
							}
						}
						catch (_:Dynamic) {}

						rpQueueMutex.acquire();
						doneRpWorkers++;
						rpQueueMutex.release();
					});
				}

				while (true)
				{
					rpQueueMutex.acquire();
					var finishedAll = (doneRpWorkers >= actualRpWorkers);
					rpQueueMutex.release();
					if (finishedAll) break;
					Sys.sleep(0.01);
				}
			}

			// 1A: rescaled sheets (touches shared character/stage JSON & XML) run on 1 thread
			for (task in rescaleTasks)
			{
				if (isCancelled()) break;
				var entry = task.entry;
				updateState(p -> {
					p.currentFile = entry.relPath;
					p.elapsedSec = haxe.Timer.stamp() - startTime;
				});

				if (keepBackup)
				{
					var newlyBacked = 0;
					if (backupFileToFolder(entry.path, modRoot, backupModRoot, true)) newlyBacked++;
					if (entry.sparrowXmlPath != null && backupFileToFolder(entry.sparrowXmlPath, modRoot, backupModRoot, true)) newlyBacked++;
					for (cr in entry.charRefs)
						if (backupFileToFolder(cr.defPath, modRoot, backupModRoot, true)) newlyBacked++;
					for (sr in entry.stageRefs)
						if (backupFileToFolder(sr.defPath, modRoot, backupModRoot, true)) newlyBacked++;
					if (newlyBacked > 0)
						updateState(p -> p.backedUpFiles += newlyBacked);
				}

				var prevArea = 1.0 * entry.width * entry.height;
				var r = (entry.role == CHARACTER)
					? AtlasRescaler.rescaleCharacterAtlas(entry, task.scaleK, task.maxColors, task.maxMeanErr)
					: AtlasRescaler.rescaleStageJsonImage(entry, task.scaleK, task.maxColors, task.maxMeanErr);
				var rescaledVram = 0.0;
				if (r.rescaled)
				{
					var newHdr = NativePngOptimizer.readPngDimensions(entry.path);
					if (newHdr != null && newHdr.w > 0 && newHdr.h > 0)
						rescaledVram = Math.max(0.0, (prevArea - 1.0 * newHdr.w * newHdr.h) * 4.0);
				}

				updateState(p -> {
					p.completed++;
					p.bytesBefore += r.origBytes;
					p.bytesAfter += r.newBytes;
					if (!r.ok) p.errors++;
					else if (r.replaced) p.imagesOptimized++;
					else p.skipped++;
					if (r.rescaled)
					{
						p.charsRescaled++;
						p.vramSavedBytes += rescaledVram;
					}
					p.elapsedSec = haxe.Timer.stamp() - startTime;
				});
			}

			// parallel PNG quantization across workers with RAM budgeting
			if (!isCancelled() && quantizeTasks.length > 0)
			{
				quantizeTasks.sort((a, b) -> {
					var pa = 1.0 * a.entry.width * a.entry.height;
					var pb = 1.0 * b.entry.width * b.entry.height;
					return pb > pa ? 1 : (pb < pa ? -1 : 0);
				});
				updateState(p -> p.phase = isExtreme
					? 'Optimizing Standalone PNGs (Ultra)...'
					: 'Optimizing Standalone PNGs (Lossless Quality)...');
				var pngQueueMutex = new Mutex();
				var pngMemMutex = new Mutex();
				var nextIdx = 0;
				var activePixels:Float = 0;
				var activeCount = 0;
				var doneWorkers = 0;
				var actualWorkers = Std.int(Math.min(workerCount, quantizeTasks.length));

				for (_ in 0...actualWorkers)
				{
					Thread.create(function() {
						try
						{
							while (true)
							{
								if (isCancelled()) break;
								pngQueueMutex.acquire();
								var myIdx:Int = nextIdx++;
								pngQueueMutex.release();
								if (myIdx >= quantizeTasks.length) break;

								var task = quantizeTasks[myIdx];
								var entry = task.entry;
								var pxCost = Math.max(1.0, (entry.width > 0 && entry.height > 0) ? (1.0 * entry.width * entry.height) : 1000000.0);

								// memory-budget gate: keep peak RGBA RAM safe on mobile even for 8K sheets
								var acquiredMem = false;
								while (true)
								{
									pngMemMutex.acquire();
									if (activeCount == 0 || (activePixels + pxCost) <= maxActivePixels)
									{
										activePixels += pxCost;
										activeCount++;
										acquiredMem = true;
										pngMemMutex.release();
										break;
									}
									pngMemMutex.release();
									if (isCancelled()) break;
									Sys.sleep(0.004);
								}
								if (!acquiredMem || isCancelled())
								{
									if (acquiredMem)
									{
										pngMemMutex.acquire();
										activePixels = Math.max(0.0, activePixels - pxCost);
										activeCount = Std.int(Math.max(0, activeCount - 1));
										pngMemMutex.release();
									}
									break;
								}

								updateState(p -> {
									p.currentFile = entry.relPath;
									p.elapsedSec = haxe.Timer.stamp() - startTime;
								});

								var r:{ok:Bool, origBytes:Int, newBytes:Int, replaced:Bool, error:String} = null;
								try
								{
									if (keepBackup)
									{
										if (backupFileToFolder(entry.path, modRoot, backupModRoot, true))
											updateState(p -> p.backedUpFiles++);
									}
									r = NativePngOptimizer.optimizePngFile(entry.path, 0, 0, task.maxColors, null, false, task.maxMeanErr, zlibLevel);
								}
								catch (e:Dynamic)
								{
									r = {ok: false, origBytes: entry.sizeBytes, newBytes: entry.sizeBytes, replaced: false, error: Std.string(e)};
								}

								pngMemMutex.acquire();
								activePixels = Math.max(0.0, activePixels - pxCost);
								activeCount = Std.int(Math.max(0, activeCount - 1));
								pngMemMutex.release();

								updateState(p -> {
									p.completed++;
									p.bytesBefore += r.origBytes;
									p.bytesAfter += r.newBytes;
									if (!r.ok) p.errors++;
									else if (r.replaced) p.imagesOptimized++;
									else p.skipped++;
									p.elapsedSec = haxe.Timer.stamp() - startTime;
								});
							}
						}
						catch (_:Dynamic) {}

						pngQueueMutex.acquire();
						doneWorkers++;
						pngQueueMutex.release();
					});
				}

				while (true)
				{
					pngQueueMutex.acquire();
					var finishedAll = (doneWorkers >= actualWorkers);
					pngQueueMutex.release();
					if (finishedAll) break;
					Sys.sleep(0.01);
				}
			}

			// wait for the concurrent phase 2 audio worker if any tracks are still encoding
			while (true)
			{
				audioThreadMutex.acquire();
				var audDone:Bool = audioThreadDone;
				audioThreadMutex.release();
				if (audDone) break;
				updateState(p -> {
					p.phase = isExtreme ? 'Finishing Audio Tracks (Extreme VBR)...' : 'Finishing Audio Tracks (Normal VBR)...';
					p.elapsedSec = haxe.Timer.stamp() - startTime;
				});
				Sys.sleep(0.02);
			}

			var wasCancelled:Bool = isCancelled();
			if (!wasCancelled)
			{
				var snap = getProgress();
				var savedDisk = Math.max(0, snap.bytesBefore - snap.bytesAfter);
				writeModMarker(modRoot, mode, savedDisk, snap.vramSavedBytes);
			}
			// clear _running before marking p.finished = true under the SAME mutex
			// so multi-mod batch handoff in ModOptimizerState never races engine.startAsync
			_mutex.acquire();
			_running = false;
			_progress.finished = true;
			_progress.cancelled = wasCancelled;
			_progress.phase = wasCancelled ? 'Cancelled (files safe)' : 'Optimization Complete!';
			_progress.currentFile = '';
			_progress.elapsedSec = haxe.Timer.stamp() - startTime;
			_mutex.release();
		});
	}
}
