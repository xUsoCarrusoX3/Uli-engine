package backend;

#if sys
import sys.FileSystem;
import sys.io.File;
#end

typedef EditorBackupEntry = {
	var name:String;
	var path:String;
	var mtime:Float;
	var songSlug:String;
}

class EditorAutosave
{
	public static inline var DEFAULT_SLOTS_PER_SONG:Int = 8;

	public static function sanitizeSegment(raw:String):String
	{
		var s:String = (raw != null) ? raw.trim() : '';
		if (s.length == 0) return 'unknown';
		var out = new StringBuf();
		for (i in 0...s.length)
		{
			var ch:String = s.charAt(i);
			var code:Int = s.charCodeAt(i);
			var isAlphaNum = (code >= 48 && code <= 57) || (code >= 65 && code <= 90) || (code >= 97 && code <= 122);
			if (isAlphaNum || ch == '-' || ch == '_' || ch == '.')
				out.add(ch);
			else
				out.add('_');
		}
		var res:String = out.toString();
		return (res.length > 0) ? res : 'unknown';
	}

	public static function ensureParentDir(filePath:String):Bool
	{
		#if sys
		if (filePath == null || filePath.length == 0) return false;
		var norm = filePath.replace('\\', '/');
		var slashIdx:Int = norm.lastIndexOf('/');
		if (slashIdx <= 0) return true;
		var dir = norm.substr(0, slashIdx);
		try
		{
			if (!FileSystem.exists(dir))
				FileSystem.createDirectory(dir);
			return FileSystem.isDirectory(dir);
		}
		catch (_:Dynamic)
		{
			return false;
		}
		#else
		return false;
		#end
	}

	public static function writeFileAtomic(targetPath:String, content:String):Bool
	{
		#if sys
		if (targetPath == null || targetPath.length == 0 || content == null) return false;
		var norm = targetPath.replace('\\', '/');
		ensureParentDir(norm);
		var tmpPath = norm + '.tmp';
		try
		{
			File.saveContent(tmpPath, content);
			if (FileSystem.exists(norm))
			{
				try
				{
					FileSystem.deleteFile(norm);
				}
				catch (_:Dynamic) {}
			}
			try
			{
				FileSystem.rename(tmpPath, norm);
			}
			catch (_:Dynamic)
			{
				File.saveContent(norm, content);
				try { if (FileSystem.exists(tmpPath)) FileSystem.deleteFile(tmpPath); } catch (_:Dynamic) {}
			}
			return true;
		}
		catch (_:Dynamic)
		{
			try { if (FileSystem.exists(tmpPath)) FileSystem.deleteFile(tmpPath); } catch (_:Dynamic) {}
			return false;
		}
		#else
		return false;
		#end
	}

	public static function saveSnapshot(editorKind:String, songSlug:String, ext:String, content:String, maxSlots:Int = DEFAULT_SLOTS_PER_SONG):String
	{
		#if sys
		if (content == null || content.length == 0) return null;
		var cleanKind:String = sanitizeSegment(editorKind);
		var cleanSlug:String = sanitizeSegment(songSlug);
		var cleanExt:String = (ext != null) ? ext.trim() : 'bkp';
		if (cleanExt.startsWith('.')) cleanExt = cleanExt.substr(1);
		if (cleanExt.length == 0) cleanExt = 'bkp';

		var dir = 'backups/$cleanKind/$cleanSlug';
		try
		{
			if (!FileSystem.exists(dir)) FileSystem.createDirectory(dir);
		}
		catch (_:Dynamic)
		{
			return null;
		}

		var stamp:String = DateTools.format(Date.now(), '%Y-%m-%d_%H-%M-%S');
		var msPart = Std.string(Math.floor((haxe.Timer.stamp() * 1000) % 1000));
		while (msPart.length < 3) msPart = '0' + msPart;
		var fileName = '${cleanSlug}_${stamp}_$msPart.$cleanExt';
		var fullPath = '$dir/$fileName';
		if (!writeFileAtomic(fullPath, content)) return null;

		if (maxSlots > 0)
		{
			var existing = listDirSnapshots(dir, cleanExt, cleanSlug);
			while (existing.length > maxSlots)
			{
				var oldest = existing.pop();
				try
				{
					if (oldest != null && FileSystem.exists(oldest.path))
						FileSystem.deleteFile(oldest.path);
				}
				catch (_:Dynamic) {}
			}
		}
		return fullPath;
		#else
		return null;
		#end
	}

	static function listDirSnapshots(dir:String, ext:String, songSlug:String):Array<EditorBackupEntry>
	{
		var out:Array<EditorBackupEntry> = [];
		#if sys
		var dotExt = '.' + ext.toLowerCase();
		try
		{
			if (!FileSystem.exists(dir) || !FileSystem.isDirectory(dir)) return out;
			for (f in FileSystem.readDirectory(dir))
			{
				var lf = f.toLowerCase();
				if (!lf.endsWith(dotExt)) continue;
				var full = '$dir/$f';
				if (FileSystem.isDirectory(full)) continue;
				var mt:Float = 0;
				try { mt = FileSystem.stat(full).mtime.getTime(); } catch (_:Dynamic) {}
				out.push({name: f, path: full, mtime: mt, songSlug: songSlug});
			}
		}
		catch (_:Dynamic) {}
		out.sort((a, b) -> (b.mtime > a.mtime) ? 1 : (b.mtime < a.mtime ? -1 : 0));
		#end
		return out;
	}

	public static function listSnapshots(editorKind:String, ?songSlug:String = null, ext:String = 'bkp', includeLegacyRoot:Bool = false):Array<EditorBackupEntry>
	{
		var out:Array<EditorBackupEntry> = [];
		#if sys
		var cleanKind:String = sanitizeSegment(editorKind);
		var cleanExt:String = (ext != null) ? ext.trim() : 'bkp';
		if (cleanExt.startsWith('.')) cleanExt = cleanExt.substr(1);
		if (cleanExt.length == 0) cleanExt = 'bkp';

		var kindDir = 'backups/$cleanKind';
		try
		{
			if (songSlug != null && songSlug.trim().length > 0)
			{
				var cleanSlug:String = sanitizeSegment(songSlug);
				out = listDirSnapshots('$kindDir/$cleanSlug', cleanExt, cleanSlug);
			}
			else if (FileSystem.exists(kindDir) && FileSystem.isDirectory(kindDir))
			{
				for (sub in FileSystem.readDirectory(kindDir))
				{
					var subDir = '$kindDir/$sub';
					if (FileSystem.isDirectory(subDir))
					{
						for (entry in listDirSnapshots(subDir, cleanExt, sub))
							out.push(entry);
					}
				}
			}
		}
		catch (_:Dynamic) {}

		if (includeLegacyRoot)
		{
			try
			{
				if (FileSystem.exists('backups') && FileSystem.isDirectory('backups'))
				{
					var dotExt = '.' + cleanExt.toLowerCase();
					for (f in FileSystem.readDirectory('backups'))
					{
						var lf = f.toLowerCase();
						if (!lf.endsWith(dotExt)) continue;
						var full = 'backups/$f';
						if (FileSystem.isDirectory(full)) continue;
						var mt:Float = 0;
						try { mt = FileSystem.stat(full).mtime.getTime(); } catch (_:Dynamic) {}
						out.push({name: f, path: full, mtime: mt, songSlug: 'legacy'});
					}
				}
			}
			catch (_:Dynamic) {}
		}

		out.sort((a, b) -> (b.mtime > a.mtime) ? 1 : (b.mtime < a.mtime ? -1 : 0));
		#end
		return out;
	}
}
