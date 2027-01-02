package mobile;

#if sys
import sys.FileSystem;
import sys.io.File;
#end

#if android
import lime.system.JNI;
import lime.utils.Assets;
import sys.thread.Thread;
#end

using StringTools;

class StorageUtil
{
	public static inline final EXTERNAL_ROOT:String = '/sdcard/.UliEngine/';
	public static inline final LEGACY_EXTERNAL_ROOT:String = '/sdcard/.UlisegasEngine/';

	#if android
	private static var _activeRoot:String = EXTERNAL_ROOT;
	private static var _migrationDone:Bool = false;
	#end

	public static inline function getStorageDirectory():String
	{
		#if android
		return _activeRoot;
		#elseif ios
		return getIosStorageRoot();
		#else
		return '';
		#end
	}

	#if ios
	private static var _iosRootCache:String = null;

	public static function getIosStorageRoot():String
	{
		if (_iosRootCache != null) return _iosRootCache;
		try
		{
			var docs:String = lime.system.System.documentsDirectory;
			if (docs != null && docs.length > 0)
			{
				_iosRootCache = haxe.io.Path.addTrailingSlash(docs.replace('\\', '/')) + '.UliEngine/';
				return _iosRootCache;
			}
		}
		catch (_:Dynamic) {}
		return '';
	}

	public static function ensureDirectories()
	{
		var root:String = getIosStorageRoot();
		if (root.length == 0) return;
		var rootNoSlash:String = root.endsWith('/') ? root.substr(0, root.length - 1) : root;
		var dirs:Array<String> = [
			rootNoSlash,
			rootNoSlash + '/mods',
			rootNoSlash + '/modsBackup',
			rootNoSlash + '/modsCache'
		];
		for (dir in dirs)
		{
			try
			{
				if (!FileSystem.exists(dir))
					FileSystem.createDirectory(dir);
			}
			catch (e:Dynamic)
			{
				trace('[StorageUtil] iOS could not create $dir: $e');
			}
		}
	}
	#end

	public static inline function getAssetsDirectory():String
	{
		return getStorageDirectory() + 'assets/';
	}

	public static inline function getModsDirectory():String
	{
		return getStorageDirectory() + 'mods/';
	}

	public static inline function getModsBackupDirectory():String
	{
		return getStorageDirectory() + 'modsBackup/';
	}

	public static inline function getModsCacheDirectory():String
	{
		return getStorageDirectory() + 'modsCache/';
	}

	public static inline function getModsListPath():String
	{
		return getStorageDirectory() + 'modsList.txt';
	}

	static var _cachedTotalRamMb:Int = -1;

	public static function getTotalRamMb():Int
	{
		if (_cachedTotalRamMb >= 0) return _cachedTotalRamMb;
		#if android
		try
		{
			var fn = JNI.createStaticMethod('com/ulisegas/ulisegasengine/MainActivity', 'getTotalRamMb', '()I');
			var res:Dynamic = fn();
			var mb:Int = (res != null) ? Std.int(res) : 0;
			_cachedTotalRamMb = mb > 0 ? mb : 0;
			return _cachedTotalRamMb;
		}
		catch (_:Dynamic) {}
		#end
		_cachedTotalRamMb = 0;
		return 0;
	}

	public static function isLowRamDevice():Bool
	{
		#if android
		var mb:Int = getTotalRamMb();
		return mb > 0 && mb <= 4300;
		#else
		return false;
		#end
	}

	public static function isUltraLowRamDevice():Bool
	{
		#if android
		var mb:Int = getTotalRamMb();
		return mb > 0 && mb <= 2700;
		#else
		return false;
		#end
	}

	public static function setFnfOriginalAppIcon(enabled:Bool)
	{
		#if android
		try
		{
			var fn = JNI.createStaticMethod('com/ulisegas/ulisegasengine/MainActivity', 'setFnfOriginalAppIcon', '(Z)V');
			fn(enabled);
		}
		catch (e:Dynamic)
		{
			trace('[StorageUtil] setFnfOriginalAppIcon failed: $e');
		}
		#end
	}

	public static function initExternalStorage()
	{
		#if android
		requestStoragePermissions(false);
		if (hasStoragePermission())
		{
			migrateLegacyStorage();
			ensureDirectories();
			copyEmbeddedAssets();
		}
		else
		{
			try
			{
				if (!FileSystem.exists('/sdcard/.UliEngine') && FileSystem.exists('/sdcard/.UlisegasEngine'))
					_activeRoot = LEGACY_EXTERNAL_ROOT;
			}
			catch (_:Dynamic) {}
		}
		#elseif ios
		ensureDirectories();
		#end
	}

	public static function consumeLowMemoryTrim():Bool
	{
		#if android
		try
		{
			var fn = JNI.createStaticMethod('com/ulisegas/ulisegasengine/MainActivity', 'consumeLowMemoryTrim', '()Z');
			return fn() == true;
		}
		catch (_:Dynamic) {}
		#end
		return false;
	}

	public static function consumePendingBenchSpec():String
	{
		#if android
		try
		{
			var fn = JNI.createStaticMethod('com/ulisegas/ulisegasengine/MainActivity', 'consumePendingBenchSpec', '()Ljava/lang/String;');
			var res:Dynamic = fn();
			return (res != null) ? Std.string(res) : '';
		}
		catch (_:Dynamic) {}
		#end
		return '';
	}

	public static function hasStoragePermission():Bool
	{
		#if android
		try
		{
			var fn = JNI.createStaticMethod('com/ulisegas/ulisegasengine/MainActivity', 'hasStoragePermission', '()Z');
			return fn() == true;
		}
		catch (e:Dynamic)
		{
			trace('[StorageUtil] hasStoragePermission failed: $e');
		}
		return false;
		#else
		return true;
		#end
	}

	public static function refreshIfPermissionGranted():Bool
	{
		#if android
		try
		{
			var consume = JNI.createStaticMethod('com/ulisegas/ulisegasengine/MainActivity', 'consumeStoragePermissionRefresh', '()Z');
			var grantedNow = consume() == true;
			if (grantedNow || (hasStoragePermission() && (!_migrationDone || !FileSystem.exists(getModsDirectory()) || !FileSystem.exists(getModsListPath()))))
			{
				migrateLegacyStorage();
				ensureDirectories();
				_assetsCopied = false;
				copyEmbeddedAssets();
				backend.Mods.updatedOnState = false;
				return grantedNow;
			}
		}
		catch (e:Dynamic)
		{
			trace('[StorageUtil] refreshIfPermissionGranted failed: $e');
		}
		#end
		return false;
	}

	#if android
	private static var _permissionsRequested:Bool = false;
	private static var _assetsCopied:Bool = false;

	public static function migrateLegacyStorage()
	{
		if (_migrationDone) return;
		var oldDir = '/sdcard/.UlisegasEngine';
		var newDir = '/sdcard/.UliEngine';
		try
		{
			if (!FileSystem.exists(oldDir))
			{
				_activeRoot = EXTERNAL_ROOT;
				_migrationDone = true;
				return;
			}

			// .UliEngine does not exist yet -> atomic O(1) folder rename (<1 ms, 0 bytes copied)
			if (!FileSystem.exists(newDir))
			{
				try
				{
					FileSystem.rename(oldDir, newDir);
					if (FileSystem.exists(newDir) && !FileSystem.exists(oldDir))
					{
						_activeRoot = EXTERNAL_ROOT;
						_migrationDone = true;
						trace('[StorageUtil] Migrated $oldDir -> $newDir atomically.');
						return;
					}
				}
				catch (e:Dynamic)
				{
					trace('[StorageUtil] Direct rename failed, trying safe per-item merge: $e');
				}
			}

			if (!FileSystem.exists(newDir))
			{
				try { FileSystem.createDirectory(newDir); } catch (_:Dynamic) {}
			}
			if (FileSystem.exists(newDir) && FileSystem.isDirectory(newDir))
			{
				moveDirectoryContentsZeroCopy(oldDir, newDir);
				// only delete legacy root if verified empty (no files and no subfolders left)
				var remaining = FileSystem.readDirectory(oldDir);
				if (remaining != null && remaining.length == 0)
				{
					try { FileSystem.deleteDirectory(oldDir); } catch (_:Dynamic) {}
					_migrationDone = !FileSystem.exists(oldDir);
					trace('[StorageUtil] Merged & removed empty legacy folder $oldDir -> $newDir.');
				}
				_activeRoot = EXTERNAL_ROOT;
			}
			else if (FileSystem.exists(oldDir))
			{
				// safety fallback: never strand user mods if destination cannot be created yet
				_activeRoot = LEGACY_EXTERNAL_ROOT;
			}
		}
		catch (e:Dynamic)
		{
			trace('[StorageUtil] migrateLegacyStorage error: $e');
			if (!FileSystem.exists(newDir) && FileSystem.exists(oldDir))
				_activeRoot = LEGACY_EXTERNAL_ROOT;
		}
	}

	private static function moveDirectoryContentsZeroCopy(srcDir:String, dstDir:String)
	{
		if (!FileSystem.exists(srcDir) || !FileSystem.isDirectory(srcDir)) return;
		var entries:Array<String> = null;
		try { entries = FileSystem.readDirectory(srcDir); } catch (_:Dynamic) { return; }
		if (entries == null) return;

		for (entry in entries)
		{
			var s = srcDir + '/' + entry;
			var d = dstDir + '/' + entry;
			try
			{
				if (!FileSystem.exists(d))
				{
					// moves whole file or entire mod subfolder in O(1) without copying bytes
					FileSystem.rename(s, d);
				}
				else if (FileSystem.isDirectory(s) && FileSystem.isDirectory(d))
				{
					moveDirectoryContentsZeroCopy(s, d);
					var left = FileSystem.readDirectory(s);
					if (left != null && left.length == 0)
					{
						try { FileSystem.deleteDirectory(s); } catch (_:Dynamic) {}
					}
				}
			}
			catch (e:Dynamic)
			{
				trace('[StorageUtil] Skip moving $s -> $d: $e');
			}
		}
	}

	public static function ensureDirectories()
	{
		migrateLegacyStorage();

		var rootNoSlash:String = _activeRoot.endsWith('/') ? _activeRoot.substr(0, _activeRoot.length - 1) : _activeRoot;
		var dirs:Array<String> = [
			rootNoSlash,
			rootNoSlash + '/mods',
			rootNoSlash + '/modsCache'
		];

		for (dir in dirs)
		{
			try
			{
				if (!FileSystem.exists(dir))
					FileSystem.createDirectory(dir);
			}
			catch (e:Dynamic)
			{
				trace('[StorageUtil] Could not create $dir: $e');
			}
		}

		try
		{
			var listPath:String = getModsListPath();
			if (!FileSystem.exists(listPath))
				File.saveContent(listPath, '');
		}
		catch (e:Dynamic)
		{
			trace('[StorageUtil] Could not create modsList.txt: $e');
		}
	}

	private static function deleteDirectoryRecursive(dir:String)
	{
		if (dir == null || !FileSystem.exists(dir))
			return;
		var cleanDir:String = dir.endsWith('/') ? dir.substr(0, dir.length - 1) : dir;
		for (entry in FileSystem.readDirectory(cleanDir))
		{
			var full = cleanDir + '/' + entry;
			if (FileSystem.isDirectory(full))
				deleteDirectoryRecursive(full);
			else
				FileSystem.deleteFile(full);
		}
		FileSystem.deleteDirectory(cleanDir);
	}

	public static function copyEmbeddedAssets()
	{
		if (_assetsCopied) return;
		var modsMarkerPath = getModsDirectory() + '.full_mods_copied';

		// check completion marker first to avoid scanning thousands of APK entries via Assets.list on every cold start
		try
		{
			if (FileSystem.exists(modsMarkerPath))
			{
				var markerVal = StringTools.trim(File.getContent(modsMarkerPath));
				if (markerVal == 'ok_tpl')
				{
					_assetsCopied = true;
					return;
				}
			}
		}
		catch (_:Dynamic) {}

		// only copy bundled mods/ if any exist; base assets are loaded directly from the APK
		var assetList:Array<String> = [];
		try
		{
			for (id in Assets.list())
			{
				if (id != null && id.startsWith('mods/'))
					assetList.push(id);
			}
		}
		catch (e:Dynamic)
		{
			trace('[StorageUtil] Assets.list failed: $e');
			return;
		}

		if (assetList.length == 0)
		{
			_assetsCopied = true;
			try { File.saveContent(modsMarkerPath, 'ok_tpl'); } catch (_:Dynamic) {}
			return;
		}

		_assetsCopied = true;

		Thread.create(function()
		{
			var copiedMods = 0;
			for (assetPath in assetList)
			{
				try
				{
					var destPath:String = EXTERNAL_ROOT + assetPath;
					if (FileSystem.exists(destPath)) continue;

					var lastSlash:Int = destPath.lastIndexOf('/');
					if (lastSlash > 0)
						createDirectoryRecursive(destPath.substr(0, lastSlash));

					var bytes = Assets.getBytes(assetPath);
					if (bytes != null)
					{
						File.saveBytes(destPath, bytes);
						copiedMods++;
					}
				}
				catch (_:Dynamic) {}
			}

			try
			{
				if (FileSystem.exists(getModsDirectory()))
				{
					File.saveContent(modsMarkerPath, 'ok_tpl');
					if (copiedMods > 0)
						backend.Mods.updatedOnState = false;
				}
			}
			catch (_:Dynamic) {}
		});
	}

	private static function createDirectoryRecursive(dir:String)
	{
		if (dir == null || dir.length == 0 || FileSystem.exists(dir))
			return;

		var parts:Array<String> = dir.split('/');
		var current = '';
		for (part in parts)
		{
			if (part.length == 0)
			{
				current += '/';
				continue;
			}
			current += (current.endsWith('/') || current.length == 0 ? '' : '/') + part;
			if (!FileSystem.exists(current))
				FileSystem.createDirectory(current);
		}
	}

	public static function requestStoragePermissions(force:Bool = false)
	{
		if (_permissionsRequested && !force) return;
		_permissionsRequested = true;
		try
		{
			if (hasStoragePermission()) return;
			var req = JNI.createStaticMethod('com/ulisegas/ulisegasengine/MainActivity', 'requestStoragePermission', '()V');
			req();
		}
		catch (e:Dynamic)
		{
			trace('[StorageUtil] Permission request skipped/failed: $e');
		}
	}

	public static function needsExternalAssetsExtract():Bool
	{
		if (!hasStoragePermission()) return false;
		try
		{
			var fn = JNI.createStaticMethod('com/ulisegas/ulisegasengine/MainActivity', 'needsExternalAssetsSync', '(Ljava/lang/String;)Z');
			return fn(getAssetsDirectory()) == true;
		}
		catch (_:Dynamic) {}
		try
		{
			var dir:String = getAssetsDirectory();
			var cleanDir:String = dir.endsWith('/') ? dir.substr(0, dir.length - 1) : dir;
			if (!FileSystem.exists(cleanDir) || !FileSystem.isDirectory(cleanDir))
				return true;
			if (FileSystem.exists(cleanDir + '/.extracting'))
				return true;
			var entries = FileSystem.readDirectory(cleanDir);
			if (entries == null) return true;
			for (e in entries)
			{
				if (e != null && e.length > 0 && !e.startsWith('.'))
					return false;
			}
			return true;
		}
		catch (_:Dynamic)
		{
			return false;
		}
	}

	public static function startExternalAssetsExtract():Bool
	{
		try
		{
			var fn = JNI.createStaticMethod('com/ulisegas/ulisegasengine/MainActivity', 'startExternalAssetsExtract', '(Ljava/lang/String;)Z');
			return fn(getAssetsDirectory()) == true;
		}
		catch (e:Dynamic)
		{
			trace('[StorageUtil] startExternalAssetsExtract failed: $e');
			return false;
		}
	}

	public static function cancelExternalAssetsExtract()
	{
		try
		{
			var fn = JNI.createStaticMethod('com/ulisegas/ulisegasengine/MainActivity', 'cancelExternalAssetsExtract', '()V');
			fn();
		}
		catch (_:Dynamic) {}
	}

	public static function getExternalAssetsProgress():Dynamic
	{
		try
		{
			var fn = JNI.createStaticMethod('com/ulisegas/ulisegasengine/MainActivity', 'getExternalAssetsProgressJson', '()Ljava/lang/String;');
			var raw:String = fn();
			if (raw != null && raw.length > 2)
				return haxe.Json.parse(raw);
		}
		catch (_:Dynamic) {}
		return {state: 'error', doneFiles: 0, totalFiles: 0, doneBytes: 0.0, totalBytes: 0.0, file: '', error: 'jni_error'};
	}
	#end
}
