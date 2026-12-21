package backend;

#if sys
import haxe.io.Bytes;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;
#if target.threaded
import sys.thread.Mutex;
#end
#end

// atomic save writer with .bak recovery (desktop/android)
class SaveAtomicIO
{
	#if (sys && target.threaded)
	static var _ioMutex:Mutex = new Mutex();
	#end

	static inline function lock()
	{
		#if (sys && target.threaded)
		_ioMutex.acquire();
		#end
	}

	static inline function unlock()
	{
		#if (sys && target.threaded)
		_ioMutex.release();
		#end
	}

	public static function isValidSolString(encoded:String):Bool
	{
		if (encoded == null || encoded.length < 2) return false;
		// SharedObject.data serializes as o...g
		return encoded.charCodeAt(0) == 'o'.code && encoded.charCodeAt(encoded.length - 1) == 'g'.code;
	}

	#if sys
	static function ensureDirectory(dir:String)
	{
		if (dir == null || dir.length == 0) return;
		var norm = StringTools.replace(dir, "\\", "/");
		if (FileSystem.exists(norm)) return;

		var parts = norm.split("/");
		var acc = StringTools.startsWith(norm, "/") ? "/" : "";
		for (part in parts)
		{
			if (part == "" || part == ".") continue;
			if (acc.length > 0 && acc != "/") acc += "/";
			acc += part;
			// skip bare windows drive letter (e.g. C:)
			if (acc.length == 2 && acc.charCodeAt(1) == ':'.code) continue;
			if (!FileSystem.exists(acc))
			{
				try FileSystem.createDirectory(acc) catch (_:Dynamic) {}
			}
		}
	}

	static function writeBytesVerified(targetPath:String, bytes:Bytes):Bool
	{
		try
		{
			var out = File.write(targetPath, true);
			out.writeFullBytes(bytes, 0, bytes.length);
			out.flush();
			out.close();
			if (!FileSystem.exists(targetPath)) return false;
			var st = FileSystem.stat(targetPath);
			return st != null && st.size == bytes.length;
		}
		catch (_:Dynamic)
		{
			return false;
		}
	}

	static function replaceFileSafe(tmpPath:String, destPath:String, fallbackBytes:Bytes):Bool
	{
		try
		{
			FileSystem.rename(tmpPath, destPath);
			return true;
		}
		catch (_:Dynamic) {}

		// windows rename fails if dest exists (.bak was already rotated)
		for (attempt in 0...4)
		{
			try
			{
				if (FileSystem.exists(destPath))
					FileSystem.deleteFile(destPath);
				FileSystem.rename(tmpPath, destPath);
				return true;
			}
			catch (_:Dynamic)
			{
				if (attempt < 3)
				{
					try Sys.sleep(0.015) catch (_:Dynamic) {}
				}
			}
		}

		// direct write if rename is locked by antivirus
		var ok = writeBytesVerified(destPath, fallbackBytes);
		try { if (FileSystem.exists(tmpPath)) FileSystem.deleteFile(tmpPath); } catch (_:Dynamic) {}
		return ok;
	}

	public static function writeAtomicWithBackup(path:String, content:String, ?validateFn:String->Bool):Bool
	{
		if (path == null || path.length == 0 || content == null || content.length == 0)
			return false;
		if (validateFn != null && !validateFn(content))
			return false;

		lock();
		try
		{
			var dir = Path.directory(path);
			ensureDirectory(dir);

			var bytes = Bytes.ofString(content);
			var tmpPath = path + ".tmp";
			var bakPath = path + ".bak";
			var bakTmpPath = path + ".bak.tmp";

			if (!writeBytesVerified(tmpPath, bytes))
			{
				try { if (FileSystem.exists(tmpPath)) FileSystem.deleteFile(tmpPath); } catch (_:Dynamic) {}
				unlock();
				return false;
			}

			try
			{
				if (FileSystem.exists(path))
				{
					var oldContent = File.getContent(path);
					if (oldContent != null && oldContent.length > 0 && (validateFn == null || validateFn(oldContent)))
					{
						var oldBytes = Bytes.ofString(oldContent);
						if (writeBytesVerified(bakTmpPath, oldBytes))
							replaceFileSafe(bakTmpPath, bakPath, oldBytes);
					}
				}
			}
			catch (_:Dynamic) {}

			var swapped = replaceFileSafe(tmpPath, path, bytes);
			unlock();
			return swapped;
		}
		catch (_:Dynamic)
		{
			unlock();
			return false;
		}
	}

	public static function readBestValid<T>(path:String, parseFn:String->Null<T>, ?validateFn:String->Bool):Null<T>
	{
		if (path == null || path.length == 0) return null;

		lock();
		try
		{
			var candidates = [path, path + ".bak", path + ".tmp"];
			for (idx in 0...candidates.length)
			{
				var cand = candidates[idx];
				try
				{
					if (!FileSystem.exists(cand)) continue;
					var raw = File.getContent(cand);
					if (raw == null || raw.length == 0) continue;
					if (validateFn != null && !validateFn(raw)) continue;

					var parsed = parseFn(raw);
					if (parsed != null)
					{
						if (idx > 0)
						{
							try
							{
								var bytes = Bytes.ofString(raw);
								var healTmp = path + ".heal.tmp";
								if (writeBytesVerified(healTmp, bytes))
									replaceFileSafe(healTmp, path, bytes);
								trace('[SaveAtomicIO] Recovered save from ${idx == 1 ? ".bak" : ".tmp"}: $path');
							}
							catch (_:Dynamic) {}
						}
						unlock();
						return parsed;
					}
				}
				catch (_:Dynamic) {}
			}
			unlock();
			return null;
		}
		catch (_:Dynamic)
		{
			unlock();
			return null;
		}
	}

	public static function deleteWithBackups(path:String)
	{
		if (path == null || path.length == 0) return;
		lock();
		try
		{
			for (suffix in ["", ".bak", ".tmp", ".bak.tmp", ".heal.tmp"])
			{
				var p = path + suffix;
				try { if (FileSystem.exists(p)) FileSystem.deleteFile(p); } catch (_:Dynamic) {}
			}
		}
		catch (_:Dynamic) {}
		unlock();
	}
	#end
}
