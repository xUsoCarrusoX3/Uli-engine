package backend;

import haxe.Json;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;
import sys.io.Process;
import sys.thread.Mutex;
import sys.thread.Thread;
import flixel.util.FlxColor;
#if android
import lime.system.JNI;
#elseif desktop
import lime.ui.FileDialog;
import lime.ui.FileDialogType;
#end

typedef ModExtraEntry = {
	stripPrefix:String,
	folderName:String
};

typedef ModImportInfo = {
	valid:Bool,
	error:String,
	archivePath:String,
	archiveExt:String,
	layout:String,
	stripPrefix:String,
	folderName:String,
	modName:String,
	description:String,
	color:Int,
	restart:Bool,
	weeksCount:Int,
	songsCount:Int,
	fileCount:Int,
	totalBytes:Float,
	hasPackJson:Bool,
	previewIconPath:String,
	previewDir:String,
	existsAlready:Bool,
	extraMods:Array<ModExtraEntry>
};

private typedef ArchiveEntryInfo = {
	rawPath:String,
	normPath:String,
	size:Float,
	isDir:Bool
};

class ModImporter
{
	static final MOD_MARKERS:Array<String> = [
		'weeks', 'data', 'songs', 'images', 'characters', 'stages',
		'scripts', 'custom_events', 'custom_notetypes', 'shaders',
		'music', 'sounds', 'videos', 'fonts', 'achievements', 'language',
		'content'
	];

	static final CODENAME_ICON_PRIORITY:Array<String> = [
		'icon.png', 'icon64.png', 'icon32.png', 'icon24.png', 'icon16.png', 'data/config/icon.png'
	];

	#if android
	public static function startPicker(onPicked:String->Void, onCancelled:Void->Void, onError:String->Void)
	{
		try
		{
			var fn = JNI.createStaticMethod('com/ulisegas/ulisegasengine/MainActivity', 'openModArchivePicker', '()V');
			fn();
		}
		catch (e:Dynamic)
		{
			if (onError != null) onError('Could not open file picker: $e');
		}
	}

	public static function pollAndroidPicker():{path:String, cancelled:Bool, error:String}
	{
		var out = {path: '', cancelled: false, error: ''};
		try
		{
			var getPath = JNI.createStaticMethod('com/ulisegas/ulisegasengine/MainActivity', 'consumePendingImportArchivePath', '()Ljava/lang/String;');
			var getCancel = JNI.createStaticMethod('com/ulisegas/ulisegasengine/MainActivity', 'consumeImportCancelled', '()Z');
			var getErr = JNI.createStaticMethod('com/ulisegas/ulisegasengine/MainActivity', 'consumeImportError', '()Ljava/lang/String;');
			var p:String = getPath();
			var c = getCancel() == true;
			var e:String = getErr();
			out.path = (p != null) ? p : '';
			out.cancelled = c;
			out.error = (e != null) ? e : '';
		}
		catch (_:Dynamic) {}
		return out;
	}

	public static function hasPendingExternalArchive():Bool
	{
		try
		{
			var fn = JNI.createStaticMethod('com/ulisegas/ulisegasengine/MainActivity', 'hasPendingExternalArchive', '()Z');
			return fn() == true;
		}
		catch (_:Dynamic) {}
		return false;
	}

	public static function pollExternalArchive():{active:Bool, path:String, error:String}
	{
		var out = {active: false, path: '', error: ''};
		try
		{
			var isPending = JNI.createStaticMethod('com/ulisegas/ulisegasengine/MainActivity', 'hasPendingExternalArchive', '()Z');
			var getPath = JNI.createStaticMethod('com/ulisegas/ulisegasengine/MainActivity', 'consumePendingExternalArchivePath', '()Ljava/lang/String;');
			var getErr = JNI.createStaticMethod('com/ulisegas/ulisegasengine/MainActivity', 'consumeExternalArchiveError', '()Ljava/lang/String;');
			out.active = isPending() == true;
			var p:String = getPath();
			var e:String = getErr();
			out.path = (p != null) ? p : '';
			out.error = (e != null) ? e : '';
		}
		catch (_:Dynamic) {}
		return out;
	}

	public static function cleanupCachedArchive(archivePath:String)
	{
		if (archivePath == null || archivePath.length == 0) return;
		try
		{
			var fn = JNI.createStaticMethod('com/ulisegas/ulisegasengine/MainActivity', 'deleteImportCacheFile', '(Ljava/lang/String;)V');
			fn(archivePath);
		}
		catch (_:Dynamic) {}
	}
	#elseif desktop
	#if linux
	static var _linuxPickerActive:Bool = false;
	static var _linuxOnUpdateHooked:Bool = false;
	static var _linuxCloseHooked:Bool = false;
	static var _linuxProcMutex:Mutex = new Mutex();
	static var _linuxPickerProc:Process = null;

	static function _onLinuxAppUpdate(_:Int):Void
	{
		pollMainThreadCallbacks();
	}

	static function _killActiveLinuxPicker():Void
	{
		_linuxProcMutex.acquire();
		var p = _linuxPickerProc;
		_linuxPickerProc = null;
		_linuxProcMutex.release();
		if (p != null)
		{
			try { p.kill(); } catch (_:Dynamic) {}
			try { p.close(); } catch (_:Dynamic) {}
		}
	}

	public static function openLinuxFileDialog(isSave:Bool, filterExts:String, defaultName:String, title:String,
		onPicked:String->Void, onCancelled:Void->Void, onError:String->Void):Bool
	{
		if (_linuxPickerActive)
			return true;

		if (lime.app.Application.current != null)
		{
			if (!_linuxOnUpdateHooked)
			{
				_linuxOnUpdateHooked = true;
				lime.app.Application.current.onUpdate.add(_onLinuxAppUpdate);
			}
			if (!_linuxCloseHooked && lime.app.Application.current.window != null)
			{
				_linuxCloseHooked = true;
				lime.app.Application.current.window.onClose.add(_killActiveLinuxPicker);
			}
		}

		_linuxPickerActive = true;
		var prevAutoPause:Bool = flixel.FlxG.autoPause;
		flixel.FlxG.autoPause = false;

		var safeTitle:String = (title != null && title.trim().length > 0) ? title.trim() : (isSave ? 'Save File' : 'Open File');
		var safeDefault:String = (defaultName != null) ? defaultName.trim() : '';
		var exts:Array<String> = [];
		if (filterExts != null && filterExts.trim().length > 0)
		{
			for (raw in filterExts.split(','))
			{
				var e = raw.trim().toLowerCase().replace('*.', '');
				while (e.startsWith('.')) e = e.substr(1);
				if (e.length > 0 && !exts.contains(e)) exts.push(e);
			}
		}

		Thread.create(function() {
			var resultPath:String = null;
			var cancelled:Bool = false;
			var errMsg:String = null;
			var anyWorked:Bool = false;
			var anyToolFound:Bool = false;

			try
			{
				var home:String = Sys.getEnv('HOME');
				var startDir:String = (home != null && home.length > 0 && FileSystem.exists(home)) ? home : Sys.getCwd();
				if (!isSave)
				{
					var dl:String = Path.join([startDir, 'Downloads']);
					if (FileSystem.exists(dl) && FileSystem.isDirectory(dl))
						startDir = dl;
				}
				var startPath:String = (safeDefault.length > 0) ? Path.join([startDir, Path.withoutDirectory(safeDefault)]) : startDir;

				var desk:String = (((Sys.getEnv('XDG_CURRENT_DESKTOP') != null) ? Sys.getEnv('XDG_CURRENT_DESKTOP') : '')
					+ ' '
					+ ((Sys.getEnv('XDG_SESSION_DESKTOP') != null) ? Sys.getEnv('XDG_SESSION_DESKTOP') : '')).toLowerCase();
				var preferKde:Bool = desk.indexOf('kde') >= 0 || desk.indexOf('plasma') >= 0;

				var order:Array<String> = preferKde ? ['kdialog', 'zenity', 'qarma'] : ['zenity', 'kdialog', 'qarma'];
				var envBase:Array<String> = [
					'-u', '__NV_PRIME_RENDER_OFFLOAD',
					'-u', '__GLX_VENDOR_LIBRARY_NAME',
					'-u', '__VK_LAYER_NV_optimus',
					'-u', 'DRI_PRIME'
				];

				var kPatterns:Array<String> = [for (e in exts) '*.$e'];
				var zPatterns:Array<String> = [];
				for (e in exts)
				{
					zPatterns.push('*.$e');
					var up = e.toUpperCase();
					if (up != e) zPatterns.push('*.$up');
				}

				for (tool in order)
				{
					var chk = runProcessNoWindow('which', [tool]);
					if (chk.code != 0 || chk.stdout.trim().length == 0)
						continue;
					anyToolFound = true;

					var args:Array<String> = envBase.copy();
					if (tool == 'kdialog')
					{
						args.push('kdialog');
						args.push('--title');
						args.push(safeTitle);
						args.push(isSave ? '--getsavefilename' : '--getopenfilename');
						args.push(isSave ? startPath : startDir);
						if (kPatterns.length > 0)
							args.push(kPatterns.join(' '));
					}
					else
					{
						if (tool == 'zenity')
							args.push('GSK_RENDERER=cairo');
						args.push(tool);
						args.push('--file-selection');
						args.push('--title=' + safeTitle);
						if (isSave)
						{
							args.push('--save');
							args.push('--filename=' + startPath);
						}
						else
						{
							args.push('--filename=' + (startDir.endsWith('/') ? startDir : (startDir + '/')));
						}
						if (zPatterns.length > 0)
						{
							args.push('--file-filter=Supported | ' + zPatterns.join(' '));
							args.push('--file-filter=All files | *');
						}
					}

					var proc:Process = null;
					var outText:String = '';
					var code:Int = -1;
					try
					{
						proc = new Process('env', args);
						_linuxProcMutex.acquire();
						_linuxPickerProc = proc;
						_linuxProcMutex.release();

						try { outText = proc.stdout.readAll().toString(); } catch (_:Dynamic) {}
						try { code = proc.exitCode(); } catch (_:Dynamic) { code = -1; }
					}
					catch (_:Dynamic)
					{
						code = -1;
					}
					_linuxProcMutex.acquire();
					if (_linuxPickerProc == proc) _linuxPickerProc = null;
					_linuxProcMutex.release();
					if (proc != null)
						try { proc.close(); } catch (_:Dynamic) {}

					if (code == 0)
					{
						anyWorked = true;
						var picked:String = '';
						for (line in outText.replace('\r', '').split('\n'))
						{
							var trimmed = line.trim();
							if (trimmed.length > 0)
							{
								picked = trimmed;
								break;
							}
						}
						if (picked.length > 0)
							resultPath = picked;
						else
							cancelled = true;
						break;
					}
					else if (code == 1)
					{
						anyWorked = true;
						cancelled = true;
						break;
					}
				}

				if (!anyWorked)
				{
					errMsg = anyToolFound
						? 'Linux file dialog failed to open.'
						: 'No file dialog tool found (install kdialog or zenity).';
				}
			}
			catch (e:Dynamic)
			{
				errMsg = 'Could not open file dialog: $e';
			}

			queueMainThread(function() {
				_linuxPickerActive = false;
				flixel.FlxG.autoPause = prevAutoPause;
				if (errMsg != null)
				{
					if (onError != null) onError(errMsg);
				}
				else if (cancelled || resultPath == null || resultPath.length == 0)
				{
					if (onCancelled != null) onCancelled();
				}
				else
				{
					if (onPicked != null) onPicked(resultPath);
				}
			});
		});
		return true;
	}
	#end

	public static function startPicker(onPicked:String->Void, onCancelled:Void->Void, onError:String->Void)
	{
		#if linux
		openLinuxFileDialog(false, 'zip,rar,7z', null, Language.getPhrase('import_mod_dialog_title', 'Import Mod Archive (.zip / .rar)'), onPicked, onCancelled, onError);
		return;
		#end
		try
		{
			var dlg = new FileDialog();
			dlg.onSelect.add(function(path:String) {
				if (path != null && path.trim().length > 0)
				{
					if (onPicked != null) onPicked(path);
				}
				else
				{
					if (onCancelled != null) onCancelled();
				}
			});
			dlg.onCancel.add(function() {
				if (onCancelled != null) onCancelled();
			});
			var ok:Bool = dlg.browse(FileDialogType.OPEN, 'zip,rar,7z', null, Language.getPhrase('import_mod_dialog_title', 'Import Mod Archive (.zip / .rar)'));
			if (!ok && onError != null)
				onError('Native file picker is not supported on this platform.');
		}
		catch (e:Dynamic)
		{
			if (onError != null) onError('Could not open file dialog: $e');
		}
	}

	public static function cleanupCachedArchive(archivePath:String)
	{
		// desktop reads directly from the user-selected file; never delete it
	}
	#else
	public static function startPicker(onPicked:String->Void, onCancelled:Void->Void, onError:String->Void)
	{
		if (onError != null)
			onError('Use the URL/GameBanana Downloader or place .zip/.7z mods in Documents/.UliEngine/mods/ on iOS.');
	}

	public static function cleanupCachedArchive(archivePath:String)
	{
		#if ios
		if (archivePath == null || archivePath.length == 0) return;
		var norm = archivePath.replace('\\', '/').toLowerCase();
		if (norm.indexOf('/.gb_tmp/') >= 0 || norm.indexOf('/.preview_tmp/') >= 0 || norm.indexOf('/modscache/') >= 0)
		{
			try
			{
				if (FileSystem.exists(archivePath) && !FileSystem.isDirectory(archivePath))
					FileSystem.deleteFile(archivePath);
			}
			catch (_:Dynamic) {}
		}
		#end
	}

	static function isSafeZipRelPath(rel:String):Bool
	{
		if (rel == null || rel.length == 0) return false;
		if (rel.startsWith('/') || rel.indexOf(':') >= 0) return false;
		for (seg in rel.split('/'))
			if (seg == '..') return false;
		return true;
	}

	static function extractZipPureHaxe(archivePath:String, stripPrefix:String, destDir:String, ?wantedRel:Array<String> = null):String
	{
		if (!archivePath.toLowerCase().endsWith('.zip'))
			return 'Only .zip archives are supported on iOS right now.';
		try
		{
			var normStrip:String = (stripPrefix != null) ? normalizePath(stripPrefix) : '';
			if (normStrip.length > 0 && !normStrip.endsWith('/')) normStrip += '/';
			var wantedSet:Map<String, Bool> = null;
			if (wantedRel != null && wantedRel.length > 0)
			{
				wantedSet = new Map();
				for (w in wantedRel)
				{
					var nw = normalizePath(w).toLowerCase();
					if (nw.length > 0) wantedSet.set(nw, true);
				}
			}
			var inp = sys.io.File.read(archivePath, true);
			var zEntries = haxe.zip.Reader.readZip(inp);
			inp.close();
			var extracted:Int = 0;
			for (entry in zEntries)
			{
				var raw:String = entry.fileName != null ? entry.fileName.replace('\\', '/') : '';
				if (raw.length == 0) continue;
				var isDir:Bool = raw.endsWith('/');
				var norm:String = normalizePath(raw);
				if (norm.length == 0 || isIgnoredPath(norm)) continue;
				var rel:String = norm;
				if (normStrip.length > 0)
				{
					if (!rel.startsWith(normStrip)) continue;
					rel = rel.substr(normStrip.length);
				}
				if (rel.length == 0 || !isSafeZipRelPath(rel)) continue;
				if (wantedSet != null && (isDir || !wantedSet.exists(rel.toLowerCase()))) continue;
				var destPath:String = Path.addTrailingSlash(destDir) + rel;
				if (isDir)
				{
					ensureDirRecursive(destPath);
				}
				else
				{
					var slashIdx:Int = destPath.lastIndexOf('/');
					if (slashIdx > 0) ensureDirRecursive(destPath.substr(0, slashIdx));
					haxe.zip.Tools.uncompress(entry);
					sys.io.File.saveBytes(destPath, entry.data);
					extracted++;
				}
			}
			if (wantedSet == null && extracted == 0)
				return 'Archive contained no extractable mod files.';
			return 'OK';
		}
		catch (e:Dynamic)
		{
			return 'ZIP extraction failed: $e';
		}
	}
	#end

	public static function cleanupPreview(info:ModImportInfo)
	{
		if (info != null && info.previewDir != null && info.previewDir.length > 0 && FileSystem.exists(info.previewDir))
		{
			deleteDirRecursive(info.previewDir);
		}
	}

	static var _cbMutex:Mutex = new Mutex();
	static var _pendingCallbacks:Array<Void->Void> = [];

	static function queueMainThread(cb:Void->Void)
	{
		if (cb == null) return;
		_cbMutex.acquire();
		_pendingCallbacks.push(cb);
		_cbMutex.release();
	}

	public static function pollMainThreadCallbacks()
	{
		var batch:Array<Void->Void> = null;
		_cbMutex.acquire();
		if (_pendingCallbacks.length > 0)
		{
			batch = _pendingCallbacks.copy();
			_pendingCallbacks.resize(0);
		}
		_cbMutex.release();
		if (batch != null)
		{
			for (fn in batch)
				fn();
		}
	}

	public static function hasRar5Support():Bool
	{
		#if (linux && sys)
		try
		{
			var rarCodecs = [
				'/usr/lib/7zip/Codecs/Rar.so',
				'/usr/lib/p7zip/Codecs/Rar.so',
				'/usr/libexec/7zip/Codecs/Rar.so',
				'/usr/lib/x86_64-linux-gnu/7zip/Codecs/Rar.so'
			];
			for (p in rarCodecs)
				if (FileSystem.exists(p)) return true;
			var u = runProcessNoWindow('which', ['unrar']);
			if (u.code == 0 && u.stdout.trim().length > 0) return true;
		}
		catch (_:Dynamic) {}
		return false;
		#else
		return true;
		#end
	}

	public static function detectRarInstallCommand():{cmd:String, args:Array<String>, label:String}
	{
		#if (linux && sys)
		try
		{
			var pk = runProcessNoWindow('which', ['pkexec']);
			if (pk.code != 0 || pk.stdout.trim().length == 0) return null;
			if (runProcessNoWindow('which', ['apt-get']).code == 0)
				return {cmd: 'pkexec', args: ['apt-get', 'install', '-y', '7zip-rar', 'unrar'], label: '7zip-rar / unrar'};
			if (runProcessNoWindow('which', ['dnf']).code == 0)
				return {cmd: 'pkexec', args: ['dnf', 'install', '-y', 'unrar'], label: 'unrar'};
			if (runProcessNoWindow('which', ['pacman']).code == 0)
				return {cmd: 'pkexec', args: ['pacman', '-S', '--noconfirm', 'unrar'], label: 'unrar'};
			if (runProcessNoWindow('which', ['zypper']).code == 0)
				return {cmd: 'pkexec', args: ['zypper', 'install', '-y', 'unrar'], label: 'unrar'};
		}
		catch (_:Dynamic) {}
		#end
		return null;
	}

	public static function installRarSupportAsync(onDone:Bool->String->Void)
	{
		#if (linux && sys)
		var spec = detectRarInstallCommand();
		if (spec == null)
		{
			queueMainThread(function() {
				if (onDone != null) onDone(false, 'No se encontró pkexec ni gestor de paquetes compatible.');
			});
			return;
		}
		Thread.create(function() {
			var ok = false;
			var errMsg = '';
			try
			{
				var proc = new sys.io.Process(spec.cmd, spec.args);
				var errBuf = new haxe.io.BytesOutput();
				var doneErr = new sys.thread.Lock();
				Thread.create(function() {
					try { var b = proc.stderr.readAll(); errBuf.writeBytes(b, 0, b.length); } catch (_:Dynamic) {}
					doneErr.release();
				});
				var exitCode = proc.exitCode();
				doneErr.wait(3.0);
				proc.close();
				errMsg = errBuf.getBytes().toString().trim();
				ok = (exitCode == 0) && hasRar5Support();
				if (!ok && errMsg.length == 0)
					errMsg = exitCode == 126 || exitCode == 127 ? 'Instalación cancelada.' : 'No se pudo instalar (${exitCode}).';
			}
			catch (e:Dynamic)
			{
				ok = false;
				errMsg = Std.string(e);
			}
			queueMainThread(function() {
				if (onDone != null) onDone(ok, errMsg);
			});
		});
		#else
		if (onDone != null) onDone(true, '');
		#end
	}

	public static function inspectAsync(archivePath:String, onDone:ModImportInfo->Void)
	{
		Thread.create(function() {
			var info:ModImportInfo = null;
			try
			{
				info = inspectArchive(archivePath);
			}
			catch (e:Dynamic)
			{
				info = makeInvalidInfo(archivePath, Std.string(e));
			}
			if (info == null)
				info = makeInvalidInfo(archivePath, 'Failed to inspect archive.');
			queueMainThread(function() {
				if (onDone != null) onDone(info);
			});
		});
	}

	public static function extractAsync(info:ModImportInfo, onDone:Bool->String->Void)
	{
		Thread.create(function() {
			var err:String = null;
			var ok = false;
			try
			{
				err = performExtract(info);
				ok = (err == null || err.length == 0);
			}
			catch (e:Dynamic)
			{
				ok = false;
				err = Std.string(e);
			}
			cleanupPreview(info);
			cleanupCachedArchive(info.archivePath);
			queueMainThread(function() {
				if (ok)
				{
					online.substates.OnlineCharacterSelectSubState.invalidateCache();
					online.OnlineCharPreviewUtil.invalidateSkinSourceCache();
				}
				if (onDone != null) onDone(ok, err);
			});
		});
	}

	static function makeInvalidInfo(archivePath:String, error:String):ModImportInfo
	{
		return {
			valid: false,
			error: error,
			archivePath: archivePath,
			archiveExt: Path.extension(archivePath != null ? archivePath : '').toUpperCase(),
			layout: '',
			stripPrefix: '',
			folderName: '',
			modName: '',
			description: '',
			color: 0xFF5B7CFF,
			restart: false,
			weeksCount: 0,
			songsCount: 0,
			fileCount: 0,
			totalBytes: 0,
			hasPackJson: false,
			previewIconPath: null,
			previewDir: null,
			existsAlready: false,
			extraMods: []
		};
	}

	public static function getInstalledFolders(info:ModImportInfo):Array<String>
	{
		var out:Array<String> = [];
		if (info == null) return out;
		if (info.folderName != null && info.folderName.trim().length > 0)
			out.push(info.folderName.trim());
		if (info.extraMods != null)
		{
			for (em in info.extraMods)
			{
				if (em != null && em.folderName != null && em.folderName.trim().length > 0 && !out.contains(em.folderName.trim()))
					out.push(em.folderName.trim());
			}
		}
		return out;
	}

	static function inspectArchive(archivePath:String):ModImportInfo
	{
		if (archivePath == null || archivePath.trim().length == 0 || !FileSystem.exists(archivePath))
			return makeInvalidInfo(archivePath, 'Archive file not found.');

		var entries:Array<ArchiveEntryInfo> = [];
		var listErr:String = null;
		var isSevenZ:Bool = archivePath.toLowerCase().endsWith('.7z');

		if (isSevenZ && NativeSevenZ.isSupported())
		{
			try
			{
				var jsonStr7:String = NativeSevenZ.listEntriesJson(archivePath);
				var parsed7:Dynamic = Json.parse(jsonStr7);
				if (parsed7.error != null)
					listErr = Std.string(parsed7.error);
				else if (parsed7.entries != null)
				{
					var arr7:Array<Dynamic> = cast parsed7.entries;
					for (item in arr7)
					{
						var raw = Std.string(item.p);
						var norm:String = normalizePath(raw);
						if (norm.length == 0 || isIgnoredPath(norm)) continue;
						entries.push({
							rawPath: raw,
							normPath: norm,
							size: (item.s != null) ? Std.parseFloat(Std.string(item.s)) : 0,
							isDir: item.d == true || raw.endsWith('/') || raw.endsWith('\\')
						});
					}
				}
			}
			catch (e:Dynamic)
			{
				listErr = 'Failed to inspect 7z archive: $e';
			}
		}

		if (entries.length == 0 && (listErr != null || !isSevenZ || !NativeSevenZ.isSupported()))
		{
			var nativeSevenZErr:String = listErr;
			listErr = null;
		#if android
		try
		{
			var listFn = JNI.createStaticMethod('com/ulisegas/ulisegasengine/MainActivity', 'listModArchiveEntries', '(Ljava/lang/String;)Ljava/lang/String;');
			var jsonStr:String = listFn(archivePath);
			var parsed:Dynamic = Json.parse(jsonStr);
			if (parsed.error != null)
				listErr = Std.string(parsed.error);
			else if (parsed.entries != null)
			{
				var arr:Array<Dynamic> = cast parsed.entries;
				for (item in arr)
				{
					var raw = Std.string(item.p);
					var norm:String = normalizePath(raw);
					if (norm.length == 0 || isIgnoredPath(norm)) continue;
					entries.push({
						rawPath: raw,
						normPath: norm,
						size: (item.s != null) ? Std.parseFloat(Std.string(item.s)) : 0,
						isDir: item.d == true || raw.endsWith('/') || raw.endsWith('\\')
					});
				}
			}
		}
		catch (e:Dynamic)
		{
			listErr = 'Failed to inspect archive: $e';
		}
		#elseif ios
		try
		{
			if (isSevenZ)
				listErr = (nativeSevenZErr != null && nativeSevenZErr.length > 0) ? nativeSevenZErr : 'Could not inspect 7z archive.';
			else if (!archivePath.toLowerCase().endsWith('.zip'))
				listErr = 'Only .zip and .7z archives are supported on iOS right now.';
			else
			{
				var inp = sys.io.File.read(archivePath, true);
				var zEntries = haxe.zip.Reader.readZip(inp);
				inp.close();
				for (ze in zEntries)
				{
					var raw:String = (ze.fileName != null) ? ze.fileName : '';
					if (raw.length == 0) continue;
					var isDir:Bool = raw.endsWith('/') || raw.endsWith('\\');
					var norm:String = normalizePath(raw);
					if (norm.length == 0 || isIgnoredPath(norm)) continue;
					entries.push({
						rawPath: raw,
						normPath: norm,
						size: ze.fileSize,
						isDir: isDir
					});
				}
			}
		}
		catch (e:Dynamic)
		{
			listErr = 'Could not inspect ZIP archive: $e';
		}
		#elseif desktop
		try
		{
			var out = "";
			var errOut = "";
			var code = -1;

			var lowArc = archivePath.toLowerCase();
			#if windows
			var unrarPath:String = getUnrarPath();
			if (lowArc.endsWith('.rar') && unrarPath != null)
			{
				var res = runProcessNoWindow(unrarPath, ['lb', archivePath]);
				out = res.stdout;
				errOut = res.stderr;
				code = res.code;
			}
			else if (lowArc.endsWith('.7z'))
			{
				var res = runProcessNoWindow('7z', ['l', '-ba', '-slt', archivePath]);
				if (res.code == 0 && res.stdout.trim().length > 0)
				{
					var buf = new StringBuf();
					for (l in res.stdout.replace('\r', '').split('\n'))
						if (l.startsWith('Path = ') && l.length > 7)
						{
							var entryPath = l.substr(7);
							if (entryPath != archivePath)
								buf.add(entryPath + '\n');
						}
					out = buf.toString();
					errOut = res.stderr;
					code = 0;
				}
			}
			#else
			if (lowArc.endsWith('.zip'))
			{
				var res = runProcessNoWindow('unzip', ['-Z1', archivePath]);
				out = res.stdout;
				errOut = res.stderr;
				code = res.code;
				if (code != 0 || out.trim().length == 0)
				{
					try
					{
						var inp = sys.io.File.read(archivePath, true);
						var zEntries = haxe.zip.Reader.readZip(inp);
						inp.close();
						var buf = new StringBuf();
						for (ze in zEntries)
							if (ze.fileName != null && ze.fileName.length > 0)
								buf.add(ze.fileName + '\n');
						out = buf.toString();
						errOut = '';
						code = 0;
					}
					catch (ze:Dynamic)
					{
						errOut = Std.string(ze);
					}
				}
			}
			else if (lowArc.endsWith('.rar') || lowArc.endsWith('.7z'))
			{
				var res = runProcessNoWindow('7z', ['l', '-ba', '-slt', archivePath]);
				if (res.code == 0 && res.stdout.trim().length > 0)
				{
					var buf = new StringBuf();
					for (l in res.stdout.replace('\r', '').split('\n'))
						if (l.startsWith('Path = ') && l.length > 7)
						{
							var entryPath = l.substr(7);
							if (entryPath != archivePath)
								buf.add(entryPath + '\n');
						}
					out = buf.toString();
					errOut = res.stderr;
					code = 0;
				}
				else if (lowArc.endsWith('.rar'))
				{
					var ur = runProcessNoWindow('unrar', ['lb', archivePath]);
					out = ur.stdout;
					errOut = ur.stderr;
					code = ur.code;
				}
			}
			#end

			if (code != 0 || out.trim().length == 0)
			{
				var res = runProcessNoWindow('tar', ['-tf', archivePath]);
				out = res.stdout;
				errOut = res.stderr;
				code = res.code;
			}

			if (code != 0 && out.trim().length == 0)
			{
				listErr = (isSevenZ && nativeSevenZErr != null && nativeSevenZErr.length > 0)
					? nativeSevenZErr
					: (errOut.trim().length > 0 ? errOut.trim() : 'Unsupported or corrupted archive.');
			}
			else
			{
				for (line in out.replace('\r', '').split('\n'))
				{
					var raw:String = line;
					if (raw.trim().length == 0) continue;
					var isDir = raw.endsWith('/') || raw.endsWith('\\');
					var norm:String = normalizePath(raw);
					if (norm.length == 0 || isIgnoredPath(norm)) continue;
					entries.push({
						rawPath: raw,
						normPath: norm,
						size: 0,
						isDir: isDir
					});
				}
			}
		}
		catch (e:Dynamic)
		{
			listErr = 'Could not inspect archive: $e';
		}
		#end
		}

		if (listErr != null)
			return makeInvalidInfo(archivePath, listErr);

		var fileEntries:Array<ArchiveEntryInfo> = [for (e in entries) if (!e.isDir && !e.normPath.endsWith('/')) e];
		if (fileEntries.length == 0)
			return makeInvalidInfo(archivePath, 'The selected archive is empty.');

		// determine archive filename stem as fallback mod name
		var archiveStem:String = Path.withoutExtension(Path.withoutDirectory(archivePath.replace('\\', '/')));

		// classify layout: case 1 (root contains pack.json or mod folders) vs case 2
		var rootHasPack = false;
		var rootMarkers:Map<String, Bool> = new Map();
		var topDirs:Map<String, Array<ArchiveEntryInfo>> = new Map();

		for (e in fileEntries)
		{
			var parts:Array<String> = e.normPath.split('/');
			if (parts.length == 1)
			{
				var fnLower = parts[0].toLowerCase();
				if (fnLower == 'pack.json' || fnLower == '_polymod_meta.json')
					rootHasPack = true;
			}
			else if (parts.length >= 2)
			{
				var topLower = parts[0].toLowerCase();
				if (MOD_MARKERS.contains(topLower))
					rootMarkers.set(topLower, true);
				if (!topDirs.exists(parts[0]))
					topDirs.set(parts[0], []);
				topDirs.get(parts[0]).push(e);
			}
		}

		var rootMarkerCount:Int = Lambda.count(rootMarkers);
		var layout = '';
		var stripPrefix = '';
		var candidateFolder = '';
		var detectedNestedMods:Array<{parentPrefix:String, stripPrefix:String, folderName:String, score:Int}> = [];
		var bestParentPrefix = '';

		if (rootHasPack || rootMarkerCount > 0)
		{
			layout = 'root';
			stripPrefix = '';
			candidateFolder = archiveStem;
		}
		else
		{
			var bestPrefix = '';
			var bestFolder = '';
			var bestLayout = '';
			var bestScore = 0;

			for (topName => subEntries in topDirs)
			{
				if (topName.toLowerCase() == 'mods')
				{
					var nestedDirs:Map<String, Array<ArchiveEntryInfo>> = new Map();
					for (se in subEntries)
					{
						var ps:Array<String> = se.normPath.split('/');
						if (ps.length >= 3)
						{
							if (!nestedDirs.exists(ps[1])) nestedDirs.set(ps[1], []);
							nestedDirs.get(ps[1]).push(se);
						}
					}
					for (modSub => modFiles in nestedDirs)
					{
						var score:Int = scoreSubtree(modFiles, 2);
						if (score >= 3)
						{
							var pref = topName + '/' + modSub + '/';
							detectedNestedMods.push({parentPrefix: topName + '/', stripPrefix: pref, folderName: modSub, score: score});
							if (score > bestScore)
							{
								bestScore = score;
								bestPrefix = pref;
								bestFolder = modSub;
								bestLayout = 'nested_mods';
								bestParentPrefix = topName + '/';
							}
						}
					}
				}
				else
				{
					var score:Int = scoreSubtree(subEntries, 1);
					if (score > bestScore)
					{
						bestScore = score;
						bestPrefix = topName + '/';
						bestFolder = topName;
						bestLayout = 'folder';
						bestParentPrefix = '';
					}
					// also detect standalone engine builds bundling mods inside `<wrapper>/mods/<modName>/`
					var wrappedMods:Map<String, Array<ArchiveEntryInfo>> = new Map();
					for (se in subEntries)
					{
						var ps:Array<String> = se.normPath.split('/');
						if (ps.length >= 4 && ps[1].toLowerCase() == 'mods')
						{
							if (!wrappedMods.exists(ps[2])) wrappedMods.set(ps[2], []);
							wrappedMods.get(ps[2]).push(se);
						}
					}
					for (modSub => modFiles in wrappedMods)
					{
						var wScore:Int = scoreSubtree(modFiles, 3);
						if (wScore >= 3)
						{
							var wPref = topName + '/mods/' + modSub + '/';
							detectedNestedMods.push({parentPrefix: topName + '/mods/', stripPrefix: wPref, folderName: modSub, score: wScore});
							if (wScore > bestScore)
							{
								bestScore = wScore;
								bestPrefix = wPref;
								bestFolder = modSub;
								bestLayout = 'nested_mods';
								bestParentPrefix = topName + '/mods/';
							}
						}
					}
				}
			}

			// Deep-wrapper fallback: handle archives nested 2-4 folders deep (e.g. Wrapper/ModFolder/pack.json
			// or Wrapper/Inner/mods/ModFolder/pack.json) without matching inside asset folders like images/.
			if (bestScore == 0)
			{
				for (depth in 2...5)
				{
					var deepDirs:Map<String, {parentPrefix:String, folderName:String, files:Array<ArchiveEntryInfo>}> = new Map();
					for (e in fileEntries)
					{
						var ps:Array<String> = e.normPath.split('/');
						if (ps.length < depth + 1) continue;
						if (ps[depth - 1].toLowerCase() == 'mods') continue;
						var skip = false;
						for (di in 0...depth)
						{
							if (MOD_MARKERS.contains(ps[di].toLowerCase()))
							{
								skip = true;
								break;
							}
						}
						if (skip) continue;
						var prefParts = ps.slice(0, depth);
						var pref = prefParts.join('/') + '/';
						if (!deepDirs.exists(pref))
						{
							var par = (depth > 1) ? (ps.slice(0, depth - 1).join('/') + '/') : '';
							deepDirs.set(pref, {parentPrefix: par, folderName: ps[depth - 1], files: []});
						}
						deepDirs.get(pref).files.push(e);
					}
					var depthBestScore = 0;
					var depthBestPref = '';
					var depthBestFolder = '';
					var depthBestParent = '';
					var depthCands:Array<{parentPrefix:String, stripPrefix:String, folderName:String, score:Int}> = [];
					for (pref => infoD in deepDirs)
					{
						var sc:Int = scoreSubtree(infoD.files, depth);
						if (sc <= 0) continue;
						depthCands.push({parentPrefix: infoD.parentPrefix, stripPrefix: pref, folderName: infoD.folderName, score: sc});
						if (sc > depthBestScore)
						{
							depthBestScore = sc;
							depthBestPref = pref;
							depthBestFolder = infoD.folderName;
							depthBestParent = infoD.parentPrefix;
						}
					}
					if (depthBestScore > 0)
					{
						bestScore = depthBestScore;
						bestPrefix = depthBestPref;
						bestFolder = depthBestFolder;
						bestParentPrefix = depthBestParent;
						var isModsParent = depthBestParent.toLowerCase().endsWith('/mods/');
						if (isModsParent)
						{
							bestLayout = 'nested_mods';
							for (c in depthCands)
								if (c.parentPrefix == depthBestParent && c.score >= 3)
									detectedNestedMods.push(c);
						}
						else
						{
							bestLayout = 'folder';
						}
						break;
					}
				}
			}

			if (bestScore > 0)
			{
				layout = bestLayout;
				stripPrefix = bestPrefix;
				candidateFolder = bestFolder;
			}
		}

		if (layout.length == 0)
			return makeInvalidInfo(archivePath, 'This archive does not look like a Psych Engine mod (missing pack.json or folders like weeks/, data/, songs/, images/).');

		var rawPackJson:String = null;
		var rawPackPng:String = null;
		var relPackJson:String = null;
		var relPackPng:String = null;
		var metaFormat = '';
		var iconPriority = 99;
		var hasCodenameMarkers = false;
		var weeksSet:Map<String, Bool> = new Map();
		var songsSet:Map<String, Bool> = new Map();
		var scopedFileCount = 0;
		var totalBytes:Float = 0;

		for (e in fileEntries)
		{
			var rel:String = e.normPath;
			if (stripPrefix.length > 0)
			{
				if (!rel.startsWith(stripPrefix)) continue;
				rel = rel.substr(stripPrefix.length);
			}
			if (rel.length == 0) continue;

			scopedFileCount++;
			totalBytes += e.size;

			var lower = rel.toLowerCase();
			if (lower == 'pack.json')
			{
				rawPackJson = e.rawPath;
				relPackJson = rel;
				metaFormat = 'psych';
			}
			else if (lower == '_polymod_meta.json' && metaFormat != 'psych')
			{
				rawPackJson = e.rawPath;
				relPackJson = rel;
				metaFormat = 'polymod';
			}
			else if (lower == 'data/config/modpack.ini' && metaFormat == '')
			{
				rawPackJson = e.rawPath;
				relPackJson = rel;
				metaFormat = 'codename_ini';
				hasCodenameMarkers = true;
			}
			else if (lower == 'pack.png')
			{
				rawPackPng = e.rawPath;
				relPackPng = rel;
				iconPriority = 0;
			}
			else if (lower == '_polymod_icon.png' && iconPriority > 1)
			{
				rawPackPng = e.rawPath;
				relPackPng = rel;
				iconPriority = 1;
			}
			else
			{
				var cneIdx:Int = CODENAME_ICON_PRIORITY.indexOf(lower);
				if (cneIdx >= 0 && iconPriority > (cneIdx + 2))
				{
					rawPackPng = e.rawPath;
					relPackPng = rel;
					iconPriority = cneIdx + 2;
				}
			}

			if (lower == 'data/global.hx' || lower == 'content/order.txt'
				|| (lower.startsWith('data/characters/') && lower.endsWith('.xml'))
				|| (lower.startsWith('data/stages/') && lower.endsWith('.xml'))
				|| (lower.startsWith('songs/') && (lower.endsWith('/meta.json') || lower.contains('/charts/'))))
			{
				hasCodenameMarkers = true;
			}

			if ((lower.startsWith('weeks/') && lower.endsWith('.json'))
				|| (lower.startsWith('data/weeks/weeks/') && lower.endsWith('.xml'))
				|| (lower.startsWith('data/week data/') && lower.endsWith('.json')))
			{
				weeksSet.set(lower, true);
			}
			else if (lower.startsWith('songs/'))
			{
				var parts:Array<String> = rel.split('/');
				if (parts.length >= 3) songsSet.set(parts[1].toLowerCase(), true);
			}
			else if (lower.startsWith('content/'))
			{
				var parts:Array<String> = rel.split('/');
				if (parts.length >= 5 && parts[2].toLowerCase() == 'songs')
				{
					songsSet.set((parts[1] + '/' + parts[3]).toLowerCase(), true);
					hasCodenameMarkers = true;
				}
				else if (lower.contains('/data/weeks/weeks/') && lower.endsWith('.xml'))
				{
					weeksSet.set(lower, true);
					hasCodenameMarkers = true;
				}
			}
			else if (lower.startsWith('data/'))
			{
				var parts:Array<String> = rel.split('/');
				if (parts.length >= 3 && !['events', 'scripts', 'notetypes', 'config', 'states', 'characters', 'stages', 'weeks', 'week data'].contains(parts[1].toLowerCase()))
					songsSet.set(parts[1].toLowerCase(), true);
			}
		}

		#if desktop
		if (totalBytes <= 0)
		{
			try totalBytes = FileSystem.stat(archivePath).size catch (_:Dynamic) {}
		}
		#end

		// extract pack.json + pack.png to a temporary preview directory
		var previewDir = Path.addTrailingSlash(getTempPreviewRoot()) + 'preview_' + Std.string(Math.round(haxe.Timer.stamp() * 1000)) + '/';
		ensureDirRecursive(previewDir);

		var wantedRel:Array<String> = [];
		var wantedRaw:Array<String> = [];
		if (relPackJson != null) { wantedRel.push(relPackJson); wantedRaw.push(rawPackJson); }
		if (relPackPng != null) { wantedRel.push(relPackPng); wantedRaw.push(rawPackPng); }

		var previewStrippedPrefix = false;
		if (wantedRel.length > 0)
		{
			if (isSevenZ && NativeSevenZ.isSupported())
			{
				var res7p:String = NativeSevenZ.extractEntries(archivePath, stripPrefix, previewDir, Json.stringify(wantedRel));
				if (res7p == 'OK')
					previewStrippedPrefix = true;
			}
			if (!previewStrippedPrefix)
			{
			#if android
			try
			{
				var extFn = JNI.createStaticMethod(
					'com/ulisegas/ulisegasengine/MainActivity',
					'extractModArchiveEntries',
					'(Ljava/lang/String;Ljava/lang/String;Ljava/lang/String;Ljava/lang/String;)Ljava/lang/String;'
				);
				extFn(archivePath, stripPrefix, previewDir, Json.stringify(wantedRel));
				previewStrippedPrefix = true;
			}
			catch (_:Dynamic) {}
			#elseif ios
			if (!isSevenZ)
			{
				extractZipPureHaxe(archivePath, stripPrefix, previewDir, wantedRel);
				previewStrippedPrefix = true;
			}
			#elseif desktop
			var unrarPath:String = getUnrarPath();
			var lowArc = archivePath.toLowerCase();
			for (rawItem in wantedRaw)
			{
				try
				{
					var extractedPreview = false;
					#if windows
					if (lowArc.endsWith('.rar') && unrarPath != null)
					{
						runProcessNoWindow(unrarPath, ['x', '-y', archivePath, previewDir]);
						extractedPreview = true;
					}
					else if (lowArc.endsWith('.7z'))
					{
						var r7w = runProcessNoWindow('7z', ['x', '-y', '-o' + previewDir, archivePath, rawItem]);
						if (r7w.code == 0) extractedPreview = true;
					}
					#else
					if (lowArc.endsWith('.zip'))
					{
						var r = runProcessNoWindow('unzip', ['-o', '-q', archivePath, rawItem, '-d', previewDir]);
						if (r.code == 0) extractedPreview = true;
						else
						{
							var r7 = runProcessNoWindow('7z', ['x', '-y', '-o' + previewDir, archivePath, rawItem]);
							if (r7.code == 0) extractedPreview = true;
						}
					}
					else if (lowArc.endsWith('.7z') || lowArc.endsWith('.rar'))
					{
						var r7 = runProcessNoWindow('7z', ['x', '-y', '-o' + previewDir, archivePath, rawItem]);
						if (r7.code == 0) extractedPreview = true;
						else if (lowArc.endsWith('.rar'))
						{
							var ru = runProcessNoWindow('unrar', ['x', '-y', archivePath, rawItem, previewDir]);
							if (ru.code == 0) extractedPreview = true;
						}
					}
					#end
					if (!extractedPreview)
					{
						runProcessNoWindow('tar', ['-xf', archivePath, '-C', previewDir, rawItem]);
					}
				}
				catch (_:Dynamic) {}
			}
			#end
			}
		}

		var packJsonFile:String = (relPackJson != null) ? (previewDir + (stripPrefix.length > 0 && !previewStrippedPrefix ? stripPrefix + relPackJson : relPackJson)) : null;
		var packPngFile:String = (relPackPng != null) ? (previewDir + (stripPrefix.length > 0 && !previewStrippedPrefix ? stripPrefix + relPackPng : relPackPng)) : null;
		if (packJsonFile != null && !FileSystem.exists(packJsonFile)) packJsonFile = null;
		if (packPngFile != null && !FileSystem.exists(packPngFile)) packPngFile = null;

		var modName:String = candidateFolder;
		var modDesc = '';
		var modColor:Int = 0xFF5B7CFF;
		var modRestart = false;
		var hasPackJson:Bool = (packJsonFile != null);

		if (hasPackJson)
		{
			try
			{
				var raw = File.getContent(packJsonFile);
				if (metaFormat == 'codename_ini')
				{
					var sections = CNECompact.parseIniString(raw);
					var common = sections.get('Common');
					var pDesc = '';
					if (common != null)
					{
						if (common.exists('NAME') && common.get('NAME').trim().length > 0)
							modName = common.get('NAME').trim();
						if (common.exists('DESCRIPTION'))
							pDesc = common.get('DESCRIPTION').trim();
						if (common.exists('COLOR'))
						{
							var rgb = CNECompact.parsePackColorRGB(common.get('COLOR'));
							modColor = FlxColor.fromRGB(rgb[0], rgb[1], rgb[2]);
						}
					}
					modDesc = '[Codename Mod] ' + (pDesc.length > 0 ? pDesc : 'Codename Engine mod package.');
					if (common == null || !common.exists('COLOR')) modColor = 0xFF9C35D5;
				}
				else
				{
					var pack:Dynamic = tjson.TJSON.parse(raw);
					if (pack != null)
					{
						if (metaFormat == 'polymod')
						{
							if (pack.title != null && Std.string(pack.title).trim().length > 0)
								modName = Std.string(pack.title).trim();
							var pDesc:String = (pack.description != null) ? Std.string(pack.description).trim() : '';
							modDesc = '[V-Slice Mod] ' + pDesc;
							modColor = 0xFF58A6FF;
						}
						else
						{
							if (pack.name != null && Std.string(pack.name).trim().length > 0)
								modName = Std.string(pack.name).trim();
							if (pack.description != null)
								modDesc = Std.string(pack.description).trim();
							if (pack.color != null && Std.isOfType(pack.color, Array))
							{
								var c:Array<Dynamic> = cast pack.color;
								if (c.length >= 3)
									modColor = FlxColor.fromRGB(Std.int(c[0]), Std.int(c[1]), Std.int(c[2]));
							}
							if (pack.restart == true) modRestart = true;
						}
					}
				}
			}
			catch (_:Dynamic) {}
		}
		else if (hasCodenameMarkers)
		{
			modDesc = '[Codename Mod] Detected Codename Engine mod structure.';
			modColor = 0xFF9C35D5;
		}

		var sanitizedFolder:String = sanitizeFolderName(candidateFolder);
		if (sanitizedFolder.length == 0 || Mods.ignoreModFolders.contains(sanitizedFolder.toLowerCase()))
			sanitizedFolder = sanitizeFolderName(modName);
		if (sanitizedFolder.length == 0 || Mods.ignoreModFolders.contains(sanitizedFolder.toLowerCase()))
			sanitizedFolder = 'ImportedMod';

		var extraMods:Array<ModExtraEntry> = [];
		if (layout == 'nested_mods' && bestParentPrefix.length > 0)
		{
			var seenFolders:Map<String, Bool> = new Map();
			seenFolders.set(sanitizedFolder.toLowerCase(), true);
			detectedNestedMods.sort(function(a, b):Int {
				var al = a.folderName.toLowerCase();
				var bl = b.folderName.toLowerCase();
				return (al < bl) ? -1 : ((al > bl) ? 1 : 0);
			});
			for (cand in detectedNestedMods)
			{
				if (cand.parentPrefix != bestParentPrefix || cand.stripPrefix == stripPrefix) continue;
				var cleanExtra = sanitizeFolderName(cand.folderName);
				if (cleanExtra.length == 0 || Mods.ignoreModFolders.contains(cleanExtra.toLowerCase())) continue;
				var lowExtra = cleanExtra.toLowerCase();
				if (seenFolders.exists(lowExtra)) continue;
				seenFolders.set(lowExtra, true);
				extraMods.push({stripPrefix: cand.stripPrefix, folderName: cleanExtra});
			}
		}

		var finalDesc = modDesc.length > 0 ? modDesc : 'No description provided in pack.json.';
		if (extraMods.length > 0)
			finalDesc += ' [Pack: ${extraMods.length + 1} mods]';

		var destModPath:String = Paths.mods(sanitizedFolder);
		var existsAlready = FileSystem.exists(destModPath);

		return {
			valid: true,
			error: null,
			archivePath: archivePath,
			archiveExt: Path.extension(archivePath.replace('\\', '/')).toUpperCase(),
			layout: layout,
			stripPrefix: stripPrefix,
			folderName: sanitizedFolder,
			modName: modName,
			description: finalDesc,
			color: modColor,
			restart: modRestart,
			weeksCount: Lambda.count(weeksSet),
			songsCount: Lambda.count(songsSet),
			fileCount: scopedFileCount,
			totalBytes: totalBytes,
			hasPackJson: hasPackJson,
			previewIconPath: packPngFile,
			previewDir: previewDir,
			existsAlready: existsAlready,
			extraMods: extraMods
		};
	}

	static function scoreSubtree(entries:Array<ArchiveEntryInfo>, depthOffset:Int):Int
	{
		var hasPack = false;
		var markers:Map<String, Bool> = new Map();
		for (e in entries)
		{
			var parts:Array<String> = e.normPath.split('/');
			if (parts.length == depthOffset + 1)
			{
				var fnLower = parts[depthOffset].toLowerCase();
				if (fnLower == 'pack.json' || fnLower == '_polymod_meta.json')
					hasPack = true;
			}
			else if (parts.length >= depthOffset + 2)
			{
				var subLower = parts[depthOffset].toLowerCase();
				if (MOD_MARKERS.contains(subLower))
					markers.set(subLower, true);
				if (subLower == 'data' && parts.length == depthOffset + 3
					&& parts[depthOffset + 1].toLowerCase() == 'config'
					&& parts[depthOffset + 2].toLowerCase() == 'modpack.ini')
					hasPack = true;
			}
		}
		var score:Int = (hasPack ? 10 : 0) + Lambda.count(markers) * 3;
		return score;
	}

	static function performExtract(info:ModImportInfo):String
	{
		if (info == null || !info.valid) return 'Invalid mod package.';
		#if (android || ios)
		mobile.StorageUtil.ensureDirectories();
		#end
		var modsRoot:String = Paths.mods();
		ensureDirRecursive(modsRoot);

		var finalDest:String = modsRoot + info.folderName;
		var stageDir = modsRoot + '.import_stage_' + Std.string(Math.round(haxe.Timer.stamp() * 1000));
		if (FileSystem.exists(stageDir)) deleteDirRecursive(stageDir);
		ensureDirRecursive(stageDir);

		var isSevenZ:Bool = info.archivePath.toLowerCase().endsWith('.7z');
		var extractedStrippedPrefix = false;
		var nativeSevenZDone = false;
		var nativeSevenZErr = '';

		if (isSevenZ && NativeSevenZ.isSupported())
		{
			var res7:String = NativeSevenZ.extractEntries(info.archivePath, info.stripPrefix, stageDir, '');
			if (res7 == 'OK')
			{
				nativeSevenZDone = true;
				extractedStrippedPrefix = true;
			}
			else
			{
				nativeSevenZErr = res7;
			}
		}

		#if android
		var extFn = JNI.createStaticMethod(
			'com/ulisegas/ulisegasengine/MainActivity',
			'extractModArchiveEntries',
			'(Ljava/lang/String;Ljava/lang/String;Ljava/lang/String;Ljava/lang/String;)Ljava/lang/String;'
		);
		if (!nativeSevenZDone)
		{
			var result:String = extFn(info.archivePath, info.stripPrefix, stageDir, '');
			if (result != 'OK')
			{
				deleteDirRecursive(stageDir);
				var errMsg = (result != null && result.length > 0) ? result : nativeSevenZErr;
				return (errMsg != null && errMsg.length > 0) ? errMsg : 'Extraction failed.';
			}
			extractedStrippedPrefix = true;
		}
		#elseif ios
		if (!nativeSevenZDone)
		{
			var iosResult:String = isSevenZ
				? ((nativeSevenZErr.length > 0) ? nativeSevenZErr : '7z extraction failed.')
				: extractZipPureHaxe(info.archivePath, info.stripPrefix, stageDir, null);
			if (iosResult != 'OK')
			{
				deleteDirRecursive(stageDir);
				return iosResult;
			}
			extractedStrippedPrefix = true;
		}
		#elseif desktop
		if (!nativeSevenZDone)
		{
		var extractedOk = false;
		var errOut = nativeSevenZErr;

		var lowArc = info.archivePath.toLowerCase();
		#if windows
		var unrarPath:String = getUnrarPath();
		if (lowArc.endsWith('.rar') && unrarPath != null)
		{
			try
			{
				var res = runProcessNoWindow(unrarPath, ['x', '-y', info.archivePath, stageDir]);
				errOut = res.stderr;
				if (res.code == 0) extractedOk = true;
			}
			catch (_:Dynamic) {}
		}
		else if (lowArc.endsWith('.7z'))
		{
			try
			{
				var r7w = runProcessNoWindow('7z', ['x', '-y', '-o' + stageDir, info.archivePath]);
				if (r7w.stderr != null && r7w.stderr.trim().length > 0) errOut = r7w.stderr;
				if (r7w.code == 0) extractedOk = true;
			}
			catch (_:Dynamic) {}
		}
		#else
		if (lowArc.endsWith('.zip'))
		{
			try
			{
				var res = runProcessNoWindow('unzip', ['-o', '-q', info.archivePath, '-d', stageDir]);
				errOut = res.stderr;
				if (res.code == 0) extractedOk = true;
				else
				{
					var r7 = runProcessNoWindow('7z', ['x', '-y', '-o' + stageDir, info.archivePath]);
					if (r7.stderr != null && r7.stderr.trim().length > 0) errOut = r7.stderr;
					if (r7.code == 0) extractedOk = true;
				}
			}
			catch (_:Dynamic) {}
		}
		else if (lowArc.endsWith('.7z') || lowArc.endsWith('.rar'))
		{
			try
			{
				var r7 = runProcessNoWindow('7z', ['x', '-y', '-o' + stageDir, info.archivePath]);
				if (r7.stderr != null && r7.stderr.trim().length > 0) errOut = r7.stderr;
				if (r7.code == 0) extractedOk = true;
				else if (lowArc.endsWith('.rar'))
				{
					var ru = runProcessNoWindow('unrar', ['x', '-y', info.archivePath, stageDir]);
					if (ru.code == 0) extractedOk = true;
					else if ((r7.stdout != null && r7.stdout.indexOf('Unsupported Method') >= 0) || (r7.stderr != null && r7.stderr.indexOf('Unsupported Method') >= 0))
						errOut = 'RAR5 requires 7zip-rar or unrar (sudo apt install -y 7zip-rar unrar)';
					else if (ru.stderr != null && ru.stderr.trim().length > 0)
						errOut = ru.stderr;
				}
			}
			catch (_:Dynamic) {}
		}
		#end

		if (!extractedOk)
		{
			try
			{
				var res = runProcessNoWindow('tar', ['-xf', info.archivePath, '-C', stageDir]);
				if (errOut == null || errOut.indexOf('RAR5 requires') < 0)
					errOut = res.stderr;
				if (res.code == 0) extractedOk = true;
			}
			catch (_:Dynamic) {}
		}

		if (!extractedOk)
		{
			var fallbackOk = false;
			try
			{
				var checkTarget:String = stageDir;
				if (info.stripPrefix != null && info.stripPrefix.length > 0)
					checkTarget = stageDir + '/' + info.stripPrefix.substr(0, info.stripPrefix.length - 1);
				if (FileSystem.exists(checkTarget) && FileSystem.isDirectory(checkTarget) && FileSystem.readDirectory(checkTarget).length > 0)
				{
					fallbackOk = true;
				}
				else if (FileSystem.exists(stageDir) && FileSystem.isDirectory(stageDir) && FileSystem.readDirectory(stageDir).length > 0)
				{
					fallbackOk = true;
				}
			}
			catch (_:Dynamic) {}

			if (!fallbackOk)
			{
				if (lowArc.endsWith('.zip'))
				{
					// fallback 1: pure Haxe zip reader (avoids Windows bsdtar huffman table bugs & missing Linux unzip)
					try
					{
						deleteDirRecursive(stageDir);
						ensureDirRecursive(stageDir);
						var inp = sys.io.File.read(info.archivePath, true);
						var entries = haxe.zip.Reader.readZip(inp);
						inp.close();
						for (entry in entries)
						{
							var fName:String = entry.fileName != null ? entry.fileName.replace('\\', '/') : '';
							if (fName.length == 0) continue;
							while (fName.startsWith('/')) fName = fName.substr(1);
							if (fName.contains('..')) continue;
							var destPath = stageDir + '/' + fName;
							if (fName.endsWith('/'))
							{
								ensureDirRecursive(destPath);
							}
							else
							{
								var slashIdx:Int = destPath.lastIndexOf('/');
								if (slashIdx > 0) ensureDirRecursive(destPath.substr(0, slashIdx));
								haxe.zip.Tools.uncompress(entry);
								sys.io.File.saveBytes(destPath, entry.data);
							}
						}
						fallbackOk = true;
					}
					catch (_:Dynamic)
					{
						fallbackOk = false;
					}
					#if windows
					// fallback 2:.NET ZipFile via PowerShell (handles Deflate64 / Zip64 edge cases)
					if (!fallbackOk)
					{
						try
						{
							deleteDirRecursive(stageDir);
							ensureDirRecursive(stageDir);
							var psArc = info.archivePath.replace("'", "''");
							var psDst = stageDir.replace("'", "''");
							var psCmd = "Add-Type -AssemblyName System.IO.Compression.FileSystem; [System.IO.Compression.ZipFile]::ExtractToDirectory('" + psArc + "', '" + psDst + "')";
							var psProc = new Process('powershell', ['-NoProfile', '-NonInteractive', '-Command', psCmd]);
							var psErr:String = psProc.stderr.readAll().toString();
							var psCode:Int = psProc.exitCode();
							psProc.close();
							if (psCode == 0) fallbackOk = true;
							else if (psErr.trim().length > 0) errOut = psErr;
						}
						catch (_:Dynamic) {}
					}
					#end
				}
			}
			if (!fallbackOk)
			{
				deleteDirRecursive(stageDir);
				return errOut.trim().length > 0 ? errOut.trim() : 'Extraction failed.';
			}
		}

		// clean __MACOSX if created
		if (FileSystem.exists(stageDir + '/__MACOSX'))
			deleteDirRecursive(stageDir + '/__MACOSX');
		}
		#end

		var sourceRoot:String = stageDir;
		#if desktop
		if (!extractedStrippedPrefix && info.stripPrefix.length > 0)
		{
			var candidate = stageDir + '/' + info.stripPrefix.substr(0, info.stripPrefix.length - 1);
			if (FileSystem.exists(candidate) && FileSystem.isDirectory(candidate))
				sourceRoot = candidate;
			else
			{
				deleteDirRecursive(stageDir);
				return 'Expected wrapped mod folder "${info.stripPrefix}" was not found after extraction.';
			}
		}
		#end

		if (FileSystem.exists(finalDest))
			deleteDirRecursive(finalDest);

		var moved = false;
		try
		{
			FileSystem.rename(sourceRoot, finalDest);
			moved = FileSystem.exists(finalDest);
		}
		catch (_:Dynamic)
		{
			moved = false;
		}
		if (!moved)
			copyDirRecursive(sourceRoot, finalDest);

		if (info.extraMods != null && info.extraMods.length > 0)
		{
			for (em in info.extraMods)
			{
				if (em == null || em.stripPrefix == null || em.stripPrefix.length == 0 || em.folderName == null || em.folderName.length == 0)
					continue;
				var emDest:String = modsRoot + em.folderName;
				if (nativeSevenZDone)
				{
					var emStage7 = modsRoot + '.import_stage_' + Std.string(Math.round(haxe.Timer.stamp() * 1000)) + '_' + em.folderName;
					if (FileSystem.exists(emStage7)) deleteDirRecursive(emStage7);
					ensureDirRecursive(emStage7);
					var emRes7:String = NativeSevenZ.extractEntries(info.archivePath, em.stripPrefix, emStage7, '');
					if (emRes7 == 'OK')
					{
						if (FileSystem.exists(emDest)) deleteDirRecursive(emDest);
						var emMoved7 = false;
						try
						{
							FileSystem.rename(emStage7, emDest);
							emMoved7 = FileSystem.exists(emDest);
						}
						catch (_:Dynamic) {}
						if (!emMoved7) copyDirRecursive(emStage7, emDest);
					}
					if (FileSystem.exists(emStage7)) deleteDirRecursive(emStage7);
					continue;
				}
				#if android
				var emStage = modsRoot + '.import_stage_' + Std.string(Math.round(haxe.Timer.stamp() * 1000)) + '_' + em.folderName;
				if (FileSystem.exists(emStage)) deleteDirRecursive(emStage);
				ensureDirRecursive(emStage);
				var emRes:String = extFn(info.archivePath, em.stripPrefix, emStage, '');
				if (emRes == 'OK')
				{
					if (FileSystem.exists(emDest)) deleteDirRecursive(emDest);
					var emMoved = false;
					try
					{
						FileSystem.rename(emStage, emDest);
						emMoved = FileSystem.exists(emDest);
					}
					catch (_:Dynamic) {}
					if (!emMoved) copyDirRecursive(emStage, emDest);
				}
				if (FileSystem.exists(emStage)) deleteDirRecursive(emStage);
				#elseif desktop
				var emTrim = em.stripPrefix.endsWith('/') ? em.stripPrefix.substr(0, em.stripPrefix.length - 1) : em.stripPrefix;
				var emSrc = stageDir + '/' + emTrim;
				if (!FileSystem.exists(emSrc) || !FileSystem.isDirectory(emSrc)) continue;
				if (FileSystem.exists(emDest)) deleteDirRecursive(emDest);
				var emMoved = false;
				try
				{
					FileSystem.rename(emSrc, emDest);
					emMoved = FileSystem.exists(emDest);
				}
				catch (_:Dynamic) {}
				if (!emMoved) copyDirRecursive(emSrc, emDest);
				#end
			}
		}

		if (FileSystem.exists(stageDir))
			deleteDirRecursive(stageDir);

		return null;
	}

	static function normalizePath(raw:String):String
	{
		var s = raw.replace('\\', '/').trim();
		while (s.startsWith('./')) s = s.substr(2);
		while (s.startsWith('/')) s = s.substr(1);
		return s;
	}

	static function isIgnoredPath(norm:String):Bool
	{
		var lower = norm.toLowerCase();
		return lower.startsWith('__macosx/') || lower == '__macosx' || lower.endsWith('/.ds_store') || lower == '.ds_store' || lower.endsWith('/thumbs.db') || lower.contains('..');
	}

	static function sanitizeFolderName(raw:String):String
	{
		if (raw == null) return '';
		var bad = ~/[<>:"\/\\|?*\x00-\x1F]/g;
		var s = bad.replace(raw.trim(), '_');
		while (s.endsWith('.') || s.endsWith(' ')) s = s.substr(0, s.length - 1);
		return s.trim();
	}

	static function getTempPreviewRoot():String
	{
		#if (android || ios)
		return mobile.StorageUtil.getModsDirectory() + '.preview_tmp';
		#else
		var tmp:String = Sys.getEnv('TMPDIR');
		if (tmp == null || tmp.length == 0) tmp = Sys.getEnv('TEMP');
		if (tmp == null || tmp.length == 0) tmp = Sys.getEnv('TMP');
		if (tmp == null || tmp.length == 0) tmp = #if windows '.' #else '/tmp' #end;
		return Path.addTrailingSlash(tmp) + 'UliModPreview';
		#end
	}

	static function ensureDirRecursive(dir:String)
	{
		if (dir == null || dir.length == 0) return;
		var clean = dir.replace('\\', '/');
		if (clean.endsWith('/')) clean = clean.substr(0, clean.length - 1);
		if (clean.length == 0 || FileSystem.exists(clean)) return;

		var parts:Array<String> = clean.split('/');
		var cur = clean.startsWith('/') ? '/' : '';
		for (i in 0...parts.length)
		{
			var part:String = parts[i];
			if (part.length == 0) continue;
			if (i == 0 && part.endsWith(':'))
				cur = part;
			else
				cur += (cur.length == 0 || cur.endsWith('/') ? '' : '/') + part;
			if (!FileSystem.exists(cur) && !cur.endsWith(':'))
			{
				try FileSystem.createDirectory(cur) catch (_:Dynamic) {}
			}
		}
	}

	static function copyDirRecursive(src:String, dst:String)
	{
		ensureDirRecursive(dst);
		for (entry in FileSystem.readDirectory(src))
		{
			var sp = src + '/' + entry;
			var dp = dst + '/' + entry;
			if (FileSystem.isDirectory(sp))
				copyDirRecursive(sp, dp);
			else
				File.copy(sp, dp);
		}
	}

	static function deleteDirRecursive(dir:String)
	{
		if (dir == null || !FileSystem.exists(dir)) return;
		var clean = dir.replace('\\', '/');
		if (clean.endsWith('/')) clean = clean.substr(0, clean.length - 1);
		try
		{
			for (entry in FileSystem.readDirectory(clean))
			{
				var full = clean + '/' + entry;
				if (FileSystem.isDirectory(full))
					deleteDirRecursive(full);
				else
					FileSystem.deleteFile(full);
			}
			FileSystem.deleteDirectory(clean);
		}
		catch (_:Dynamic) {}
	}

	static function runProcessNoWindow(cmd:String, args:Array<String>):{code:Int, stdout:String, stderr:String}
	{
		var outStr = "";
		var errStr = "";
		var code = -1;
		#if sys
		try
		{
			var proc = new sys.io.Process(cmd, args);
			var outBytes = new haxe.io.BytesOutput();
			var errBytes = new haxe.io.BytesOutput();
			var done1 = new sys.thread.Lock();
			var done2 = new sys.thread.Lock();

			sys.thread.Thread.create(function() {
				try
				{
					var b = proc.stdout.readAll();
					outBytes.writeBytes(b, 0, b.length);
				}
				catch (_:Dynamic) {}
				done1.release();
			});
			sys.thread.Thread.create(function() {
				try
				{
					var b = proc.stderr.readAll();
					errBytes.writeBytes(b, 0, b.length);
				}
				catch (_:Dynamic) {}
				done2.release();
			});

			code = proc.exitCode();
			done1.wait(5.0);
			done2.wait(5.0);
			proc.close();

			outStr = outBytes.getBytes().toString();
			errStr = errBytes.getBytes().toString();
		}
		catch (_:Dynamic) {}
		#end
		return {code: code, stdout: outStr, stderr: errStr};
	}

	static function getUnrarPath():String
	{
		#if windows
		var candidates:Array<String> = [
			'C:/Program Files/WinRAR/UnRAR.exe',
			'C:/Program Files/WinRAR/WinRAR.exe',
			'C:/Program Files (x86)/WinRAR/UnRAR.exe',
			'C:/Program Files/7-Zip/7z.exe',
			'C:/Program Files (x86)/7-Zip/7z.exe'
		];
		for (c in candidates)
		{
			if (FileSystem.exists(c)) return c;
		}
		#end
		return null;
	}
}
