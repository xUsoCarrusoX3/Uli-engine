package backend;

import backend.StageData.StageFile;
import flixel.FlxSprite;
import haxe.Json;
import haxe.io.Bytes;
import haxe.io.Path;
import openfl.display.PNGEncoderOptions;
import openfl.utils.Assets as OpenFlAssets;
import sys.FileSystem;
import sys.io.File;
#if android
import lime.system.JNI;
#elseif desktop
import lime.ui.FileDialog;
import lime.ui.FileDialogType;
#end

using StringTools;

typedef StageExportReport = {
	var ok:Bool;
	var error:String;
	var modFolder:String;
	var stageName:String;
	var modRootDir:String;
	var jsonPath:String;
	var imagesCopied:Int;
	var atlasesCopied:Int;
	var liveBitmapsBaked:Int;
	var totalSprites:Int;
	var missingImages:Array<String>;
	var exportedKeyMap:Map<String, String>;
	var displayPath:String;
	var modDisplayRoot:String;
}

class StageAssetPicker
{
	public static inline final DEFAULT_EXPORT_MOD:String = 'MyExport';
	public static function startPicker(filterMode:String, title:String, onPicked:String->Void, onCancelled:Void->Void, onError:String->Void)
	{
		#if android
		try
		{
			var fn = JNI.createStaticMethod('com/ulisegas/ulisegasengine/MainActivity', 'openStageAssetPicker', '(Ljava/lang/String;)V');
			fn(filterMode != null ? filterMode : 'any');
		}
		catch (e:Dynamic)
		{
			if (onError != null) onError('Could not open Android picker: $e');
		}
		#elseif desktop
		try
		{
			var dlg = new FileDialog();
			dlg.onSelect.add(function(path:String) {
				if (path != null && path.trim().length > 0)
				{
					if (onPicked != null) onPicked(path);
				}
				else if (onCancelled != null) onCancelled();
			});
			dlg.onCancel.add(function() {
				if (onCancelled != null) onCancelled();
			});
			var filterStr:String = switch (filterMode)
			{
				case 'png': 'png';
				case 'image': 'png,jpg,jpeg';
				case 'xml': 'xml,txt,json';
				case 'json': 'json';
				default: 'png,xml,txt,json';
			};
			var ok:Bool = dlg.browse(FileDialogType.OPEN, filterStr, null, title != null ? title : 'Select Stage Asset');
			if (!ok && onError != null)
				onError('Native file dialog is not supported on this platform.');
		}
		catch (e:Dynamic)
		{
			if (onError != null) onError('Could not open file dialog: $e');
		}
		#else
		if (onError != null) onError('File picking is not supported on this target.');
		#end
	}

	#if android
	public static function pollAndroidPicker():{path:String, cancelled:Bool, error:String}
	{
		var out = {path: '', cancelled: false, error: ''};
		try
		{
			var getPath = JNI.createStaticMethod('com/ulisegas/ulisegasengine/MainActivity', 'consumePendingStageAssetPath', '()Ljava/lang/String;');
			var getCancel = JNI.createStaticMethod('com/ulisegas/ulisegasengine/MainActivity', 'consumeStageAssetCancelled', '()Z');
			var getErr = JNI.createStaticMethod('com/ulisegas/ulisegasengine/MainActivity', 'consumeStageAssetError', '()Ljava/lang/String;');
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

	public static function pollAndroidSave():{path:String, cancelled:Bool, error:String}
	{
		var out = {path: '', cancelled: false, error: ''};
		try
		{
			var getRes = JNI.createStaticMethod('com/ulisegas/ulisegasengine/MainActivity', 'consumePendingStageSaveResult', '()Ljava/lang/String;');
			var getCancel = JNI.createStaticMethod('com/ulisegas/ulisegasengine/MainActivity', 'consumeStageSaveCancelled', '()Z');
			var getErr = JNI.createStaticMethod('com/ulisegas/ulisegasengine/MainActivity', 'consumeStageSaveError', '()Ljava/lang/String;');
			var p:String = getRes();
			var c = getCancel() == true;
			var e:String = getErr();
			out.path = (p != null) ? p : '';
			out.cancelled = c;
			out.error = (e != null) ? e : '';
		}
		catch (_:Dynamic) {}
		return out;
	}
	#end

	public static function startSaveDialog(
		suggestedFileName:String,
		mimeType:String,
		contentUtf8:String,
		onSaved:String->Void,
		onCancelled:Void->Void,
		onError:String->Void
	)
	{
		var cleanFile:String = (suggestedFileName != null && suggestedFileName.trim().length > 0) ? suggestedFileName.trim() : 'stage.json';
		var body:String = (contentUtf8 != null) ? contentUtf8 : '';
		#if android
		try
		{
			var fn = JNI.createStaticMethod('com/ulisegas/ulisegasengine/MainActivity', 'openStageFileSaver', '(Ljava/lang/String;Ljava/lang/String;Ljava/lang/String;)V');
			fn(cleanFile, mimeType != null ? mimeType : 'application/json', body);
		}
		catch (e:Dynamic)
		{
			if (onError != null) onError('Could not open Android file saver: $e');
		}
		#elseif desktop
		try
		{
			var ext = Path.extension(cleanFile).toLowerCase();
			if (ext == null || ext.length == 0) ext = 'json';
			var dlg = new FileDialog();
			dlg.onSelect.add(function(path:String) {
				if (path != null && path.trim().length > 0)
				{
					var outPath = path.trim();
					if (!outPath.toLowerCase().endsWith('.' + ext))
						outPath += '.' + ext;
					try
					{
						File.saveContent(outPath, body);
						if (onSaved != null) onSaved(outPath);
					}
					catch (err:Dynamic)
					{
						if (onError != null) onError('Failed writing file: $err');
					}
				}
				else if (onCancelled != null) onCancelled();
			});
			dlg.onCancel.add(function() {
				if (onCancelled != null) onCancelled();
			});
			var ok:Bool = dlg.browse(FileDialogType.SAVE, ext, cleanFile, 'Export Stage File');
			if (!ok && onError != null)
				onError('Native save dialog is not supported on this platform.');
		}
		catch (e:Dynamic)
		{
			if (onError != null) onError('Could not open save dialog: $e');
		}
		#else
		if (onError != null) onError('Exporting files is not supported on this target.');
		#end
	}

	public static function sanitizeName(name:String, fallback:String = 'sprite'):String
	{
		if (name == null) return fallback;
		var cleaned = ~/[^a-zA-Z0-9_\-]/g.replace(name.trim(), '_');
		while (cleaned.contains('__')) cleaned = cleaned.replace('__', '_');
		if (cleaned.length == 0) cleaned = fallback;
		return cleaned;
	}

	public static function ensureDirRecursive(dir:String)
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

	public static function ensureModStructure(targetMod:String, runsGlobally:Bool = false):String
	{
		#if android
		mobile.StorageUtil.ensureDirectories();
		#end
		#if MODS_ALLOWED
		var cleanMod:String = (targetMod != null) ? targetMod.trim() : '';
		var root:String = (cleanMod.length > 0)
			? Paths.mods(cleanMod + '/')
			: Paths.mods('');
		root = root.replace('\\', '/');
		ensureDirRecursive(root + 'stages');
		ensureDirRecursive(root + 'images');
		if (cleanMod.length > 0)
		{
			var isDefaultExport = (cleanMod == DEFAULT_EXPORT_MOD);
			var shouldRunGlobal = runsGlobally || isDefaultExport;
			var packPath = root + 'pack.json';
			if (!FileSystem.exists(packPath))
			{
				var packObj = {
					name: cleanMod,
					description: isDefaultExport
						? 'Self-contained stages exported from Uli Engine Stage Creator'
						: 'Created with Uli Engine Stage Creator',
					restart: false,
					runsGlobally: shouldRunGlobal,
					color: [39, 122, 247]
				};
				try File.saveContent(packPath, Json.stringify(packObj, '\t')) catch (_:Dynamic) {}
			}
			else if (isDefaultExport)
			{
				// keep MyExport globally discoverable so exported stages appear in chart editor & any song immediately
				try
				{
					var parsed:Dynamic = tjson.TJSON.parse(File.getContent(packPath));
					if (parsed != null && parsed.runsGlobally != true)
					{
						parsed.runsGlobally = true;
						File.saveContent(packPath, Json.stringify(parsed, '\t'));
					}
				}
				catch (_:Dynamic) {}
			}
		}
		return root;
		#else
		return 'assets/shared/';
		#end
	}

	public static function ensureModEnabledInList(modFolder:String)
	{
		#if MODS_ALLOWED
		if (modFolder == null || modFolder.trim().length == 0) return;
		var target = modFolder.trim();
		var listPath:String = mobile.StorageUtil.getModsListPath();
		var entries:Array<{name:String, enabled:Bool}> = [];
		var found = false;

		try
		{
			if (FileSystem.exists(listPath))
			{
				var raw = File.getContent(listPath);
				for (line in raw.replace('\r\n', '\n').split('\n'))
				{
					var trimmed = line.trim();
					if (trimmed.length == 0) continue;
					var parts:Array<String> = trimmed.split('|');
					var nm = parts[0].trim();
					if (nm.length == 0) continue;
					var en:Bool = (parts.length > 1) ? (parts[1].trim() == '1') : true;
					if (nm == target)
					{
						en = true;
						found = true;
					}
					entries.push({name: nm, enabled: en});
				}
			}
		}
		catch (_:Dynamic) {}

		if (!found)
			entries.push({name: target, enabled: true});

		var outLines:Array<String> = [for (e in entries) '${e.name}|${e.enabled ? "1" : "0"}'];
		try
		{
			var parentDir:String = Path.directory(listPath);
			if (parentDir != null && parentDir.length > 0) ensureDirRecursive(parentDir);
			File.saveContent(listPath, outLines.join('\n'));
		}
		catch (e:Dynamic)
		{
			trace('[StageAssetPicker] Failed updating modsList.txt: $e');
		}

		Mods.updatedOnState = false;
		Mods.parseList();
		Mods.pushGlobalMods();
		#end
	}

	public static function getModImagesDir(?stageName:String, ?targetMod:String):String
	{
		#if MODS_ALLOWED
		var modDir:String = (targetMod != null) ? targetMod.trim() : (Mods.currentModDirectory != null ? Mods.currentModDirectory.trim() : '');
		var base:String = (modDir.length > 0) ? Paths.mods('$modDir/images/') : Paths.mods('images/');
		if (stageName != null && stageName.trim().length > 0)
			base += 'stages/${sanitizeName(stageName, "custom")}/';
		return base.replace('\\', '/');
		#else
		return 'assets/shared/images/';
		#end
	}

	public static function getModStagesDir(?targetMod:String):String
	{
		#if MODS_ALLOWED
		var modDir:String = (targetMod != null) ? targetMod.trim() : (Mods.currentModDirectory != null ? Mods.currentModDirectory.trim() : '');
		var base:String = (modDir.length > 0) ? Paths.mods('$modDir/stages/') : Paths.mods('stages/');
		return base.replace('\\', '/');
		#else
		return 'assets/shared/stages/';
		#end
	}

	public static function resolveExistingImageKey(fullPath:String, ?targetMod:String):Null<String>
	{
		if (fullPath == null || fullPath.trim().length == 0) return null;
		var norm = fullPath.replace('\\', '/');
		var normLow = norm.toLowerCase();
		var modDir:String = (targetMod != null) ? targetMod.trim() : (Mods.currentModDirectory != null ? Mods.currentModDirectory.trim() : '');

		var prefixes:Array<String> = [Sys.getCwd().replace('\\', '/')];
		#if mobile
		prefixes.push(mobile.StorageUtil.getStorageDirectory().replace('\\', '/'));
		#end
		for (rawPrefix in prefixes)
		{
			var prefix:String = rawPrefix.endsWith('/') ? rawPrefix : rawPrefix + '/';
			if (normLow.startsWith(prefix.toLowerCase()))
			{
				var rel = norm.substr(prefix.length);
				var relLow = rel.toLowerCase();
				if (relLow.startsWith('assets/') && relLow.contains('/images/'))
				{
					var dotIdx:Int = rel.lastIndexOf('.');
					if (dotIdx > 0)
						return rel.substring(relLow.indexOf('/images/') + 8, dotIdx);
				}
				#if MODS_ALLOWED
				var expectedModImg:String = (modDir.length > 0) ? ('mods/' + modDir + '/images/').toLowerCase() : 'mods/images/';
				if (relLow.startsWith(expectedModImg))
				{
					var dotIdx:Int = rel.lastIndexOf('.');
					if (dotIdx > 0)
						return rel.substring(expectedModImg.length, dotIdx);
				}
				#end
			}
		}
		return null;
	}

	public static function importPickedImage(srcPath:String, stageName:String, ?targetMod:String):{imageKey:String, hasAtlas:Bool, dstDir:String, baseName:String}
	{
		var existingKey:String = resolveExistingImageKey(srcPath, targetMod);
		if (existingKey != null)
		{
			var hasAtlas = Paths.fileExists('images/$existingKey.xml', TEXT)
				|| Paths.fileExists('images/$existingKey.txt', TEXT)
				|| Paths.fileExists('images/$existingKey.json', TEXT);
			var dir = Path.directory(srcPath).replace('\\', '/');
			if (!dir.endsWith('/')) dir += '/';
			return {
				imageKey: existingKey,
				hasAtlas: hasAtlas,
				dstDir: dir,
				baseName: Path.withoutExtension(Path.withoutDirectory(srcPath))
			};
		}

		ensureModStructure(targetMod);
		var dstDir:String = getModImagesDir(stageName, targetMod);
		ensureDirRecursive(dstDir);

		var normSrc = srcPath.replace('\\', '/');
		var rawBase:String = Path.withoutExtension(Path.withoutDirectory(normSrc));
		var cleanBase:String = sanitizeName(rawBase, 'stage_prop');
		var srcNoExt:String = Path.withoutExtension(normSrc);

		var hasAtlas = false;
		if (FileSystem.exists(srcNoExt + '.png'))
			File.saveBytes(dstDir + cleanBase + '.png', File.getBytes(srcNoExt + '.png'));
		else if (FileSystem.exists(normSrc))
			File.saveBytes(dstDir + cleanBase + '.png', File.getBytes(normSrc));

		for (ext in ['xml', 'txt', 'json'])
		{
			if (FileSystem.exists('$srcNoExt.$ext'))
			{
				File.saveBytes('$dstDir$cleanBase.$ext', File.getBytes('$srcNoExt.$ext'));
				hasAtlas = true;
			}
		}

		var relPrefix:String = (stageName != null && stageName.trim().length > 0)
			? 'stages/${sanitizeName(stageName, "custom")}/'
			: '';
		return {
			imageKey: relPrefix + cleanBase,
			hasAtlas: hasAtlas,
			dstDir: dstDir,
			baseName: cleanBase
		};
	}

	public static function attachAtlasToImported(atlasSrcPath:String, dstDir:String, baseName:String):Bool
	{
		if (atlasSrcPath == null || !FileSystem.exists(atlasSrcPath)) return false;
		var ext = Path.extension(atlasSrcPath).toLowerCase();
		if (ext != 'xml' && ext != 'txt' && ext != 'json') ext = 'xml';
		ensureDirRecursive(dstDir);
		var dstPath = (dstDir.endsWith('/') ? dstDir : dstDir + '/') + baseName + '.' + ext;
		File.saveBytes(dstPath, File.getBytes(atlasSrcPath));
		return true;
	}

	public static function autoBundleStageAssets(stageJson:StageFile, sourceMod:String, targetMod:String):Int
	{
		if (stageJson == null || stageJson.objects == null) return 0;
		var copiedCount = 0;
		#if MODS_ALLOWED
		var tgtMod:String = targetMod != null ? targetMod.trim() : '';
		var srcMod:String = sourceMod != null ? sourceMod.trim() : '';
		var tgtImgRoot:String = (tgtMod.length > 0) ? Paths.mods('$tgtMod/images/') : Paths.mods('images/');
		tgtImgRoot = tgtImgRoot.replace('\\', '/');

		var usesBaseDirAsset = false;
		var baseDirName:String = (stageJson.directory != null && stageJson.directory.trim().length > 0) ? stageJson.directory.trim() : '';

		for (obj in stageJson.objects)
		{
			if (obj == null || obj.image == null || !Std.isOfType(obj.image, String)) continue;
			var key:String = cast obj.image;
			if (key.trim().length == 0) continue;

			var dstPng = tgtImgRoot + key + '.png';
			if (FileSystem.exists(dstPng)) continue;

			// try copying from sourceMod if this stage was loaded from another mod
			var foundSrcBase:String = null;
			if (srcMod.length > 0 && srcMod != tgtMod)
			{
				for (candDir in [Paths.mods('$srcMod/images/'), Paths.mods('$srcMod/shared/images/')])
				{
					if (FileSystem.exists(candDir + key + '.png')) { foundSrcBase = candDir; break; }
				}
			}
			// also check root mods/images/ when moving into a named targetMod
			if (foundSrcBase == null && tgtMod.length > 0 && FileSystem.exists(Paths.mods('images/$key.png')))
				foundSrcBase = Paths.mods('images/');

			if (foundSrcBase != null)
			{
				var dstParent:String = Path.directory(dstPng);
				ensureDirRecursive(dstParent);
				for (ext in ['png', 'xml', 'txt', 'json'])
				{
					var sp = foundSrcBase + key + '.' + ext;
					var dp = tgtImgRoot + key + '.' + ext;
					if (FileSystem.exists(sp) && !FileSystem.exists(dp))
					{
						try { File.saveBytes(dp, File.getBytes(sp)); if (ext == 'png') copiedCount++; } catch (_:Dynamic) {}
					}
				}
			}
			else if (baseDirName.length > 0)
			{
				if (Paths.anyExists('assets/$baseDirName/images/$key.png'))
					usesBaseDirAsset = true;
			}
		}

		// auto-clean stale directory
		if (baseDirName.length > 0 && !usesBaseDirAsset)
			stageJson.directory = '';
		#end
		return copiedCount;
	}

	static function normalizePathForCompare(p:String):String
	{
		if (p == null) return '';
		var norm = p.replace('\\', '/');
		while (norm.contains('//')) norm = norm.replace('//', '/');
		#if windows
		return norm.toLowerCase();
		#else
		return norm;
		#end
	}

	static function findPathCaseInsensitive(rootDir:String, relPath:String):Null<String>
	{
		if (rootDir == null || relPath == null) return null;
		var base = rootDir.replace('\\', '/');
		if (base.endsWith('/')) base = base.substr(0, base.length - 1);
		if (!FileSystem.exists(base) || !FileSystem.isDirectory(base)) return null;

		var direct = base + '/' + relPath;
		if (FileSystem.exists(direct)) return direct;

		var parts:Array<String> = relPath.replace('\\', '/').split('/');
		var cur:String = base;
		for (seg in parts)
		{
			if (seg.length == 0) continue;
			var exact = cur + '/' + seg;
			if (FileSystem.exists(exact))
			{
				cur = exact;
				continue;
			}
			var segLow = seg.toLowerCase();
			var matched:String = null;
			try
			{
				for (entry in FileSystem.readDirectory(cur))
				{
					if (entry.toLowerCase() == segLow)
					{
						matched = cur + '/' + entry;
						break;
					}
				}
			}
			catch (_:Dynamic) return null;
			if (matched == null) return null;
			cur = matched;
		}
		return FileSystem.exists(cur) ? cur : null;
	}

	static function copyFileSafe(srcPath:String, dstPath:String):Bool
	{
		if (srcPath == null || dstPath == null || !FileSystem.exists(srcPath) || FileSystem.isDirectory(srcPath))
			return false;
		if (normalizePathForCompare(srcPath) == normalizePathForCompare(dstPath))
			return true;
		try
		{
			var parent:String = Path.directory(dstPath);
			if (parent != null && parent.length > 0) ensureDirRecursive(parent);
			File.saveBytes(dstPath, File.getBytes(srcPath));
			return FileSystem.exists(dstPath);
		}
		catch (e:Dynamic)
		{
			trace('[StageAssetPicker] copyFileSafe failed ($srcPath -> $dstPath): $e');
			return false;
		}
	}

	static function copyDirectoryRecursive(srcDir:String, dstDir:String):Int
	{
		if (srcDir == null || !FileSystem.exists(srcDir) || !FileSystem.isDirectory(srcDir))
			return 0;
		if (normalizePathForCompare(srcDir) == normalizePathForCompare(dstDir))
			return 1;
		ensureDirRecursive(dstDir);
		var copied = 0;
		var entries:Array<String> = null;
		try entries = FileSystem.readDirectory(srcDir) catch (_:Dynamic) return 0;
		for (entry in entries)
		{
			if (entry.startsWith('.')) continue;
			var sp = srcDir + '/' + entry;
			var dp = dstDir + '/' + entry;
			if (FileSystem.isDirectory(sp))
				copied += copyDirectoryRecursive(sp, dp);
			else if (copyFileSafe(sp, dp))
				copied++;
		}
		return copied;
	}

	static function buildExportImageKey(origKey:String, saveName:String):String
	{
		var clean = origKey.trim().replace('\\', '/');
		var colonIdx:Int = clean.indexOf(':');
		if (colonIdx >= 0) clean = clean.substr(colonIdx + 1);
		if (clean.toLowerCase().endsWith('.png')) clean = clean.substr(0, clean.length - 4);
		while (clean.startsWith('/')) clean = clean.substr(1);

		var stagePrefix = 'stages/$saveName/';
		if (clean.toLowerCase().startsWith(stagePrefix.toLowerCase()))
			return stagePrefix + clean.substr(stagePrefix.length);

		// avoid stacking stages/<oldStage>/... when exporting under a new name
		if (clean.toLowerCase().startsWith('stages/'))
		{
			var rest = clean.substr('stages/'.length);
			var slashIdx:Int = rest.indexOf('/');
			if (slashIdx > 0 && slashIdx + 1 < rest.length)
				clean = rest.substr(slashIdx + 1);
		}

		var segs:Array<String> = [];
		for (seg in clean.split('/'))
		{
			var s = seg.trim();
			if (s.length == 0 || s == '.' || s == '..') continue;
			segs.push(sanitizeName(s, 'asset'));
		}
		if (segs.length == 0) segs.push('prop');
		return stagePrefix + segs.join('/');
	}

	static function bakeLiveSpritePng(spr:FlxSprite, dstPng:String):Bool
	{
		if (spr == null || spr.graphic == null) return false;
		try
		{
			var bmp = spr.graphic.bitmap;
			if (bmp == null || bmp.width <= 0 || bmp.height <= 0) return false;
			#if (openfl >= "9.0.0")
			if (bmp.image == null) return false;
			#end
			var ba = bmp.encode(bmp.rect, new PNGEncoderOptions());
			if (ba == null || ba.length == 0) return false;
			var parent:String = Path.directory(dstPng);
			if (parent != null && parent.length > 0) ensureDirRecursive(parent);
			var bytes:Bytes = ba;
			File.saveBytes(dstPng, bytes);
			return FileSystem.exists(dstPng);
		}
		catch (e:Dynamic)
		{
			trace('[StageAssetPicker] bakeLiveSpritePng fallback skipped: $e');
			return false;
		}
	}

	public static function exportCompleteStageMod(
		stageJson:StageFile,
		stageName:String,
		sourceMod:String,
		targetMod:String,
		?liveSprites:Map<String, FlxSprite>
	):StageExportReport
	{
		var exportMod:String = (targetMod != null && targetMod.trim().length > 0)
			? sanitizeName(targetMod.trim(), DEFAULT_EXPORT_MOD)
			: DEFAULT_EXPORT_MOD;
		var saveName:String = sanitizeName(stageName, 'custom_stage');
		var report:StageExportReport = {
			ok: false,
			error: '',
			modFolder: exportMod,
			stageName: saveName,
			modRootDir: '',
			jsonPath: '',
			imagesCopied: 0,
			atlasesCopied: 0,
			liveBitmapsBaked: 0,
			totalSprites: 0,
			missingImages: [],
			exportedKeyMap: new Map(),
			displayPath: '',
			modDisplayRoot: ''
		};

		if (stageJson == null)
		{
			report.error = 'Stage data is empty.';
			return report;
		}

		#if android
		if (!mobile.StorageUtil.hasStoragePermission())
		{
			mobile.StorageUtil.requestStoragePermissions(true);
			report.error = 'Storage permission is required to export to ${mobile.StorageUtil.getModsDirectory()}$exportMod/.\nPlease allow storage access and press Export again.';
			return report;
		}
		mobile.StorageUtil.ensureDirectories();
		#end

		#if !sys
		report.error = 'Direct mod folder export is not supported on this platform.';
		return report;
		#else
		try
		{
			var modRoot:String = ensureModStructure(exportMod, exportMod == DEFAULT_EXPORT_MOD);
			if (!modRoot.endsWith('/')) modRoot += '/';
			report.modRootDir = modRoot;
			#if android
			report.modDisplayRoot = mobile.StorageUtil.getModsDirectory() + '$exportMod/';
			#else
			report.modDisplayRoot = 'mods/$exportMod/';
			#end

			var dstImgRoot = modRoot + 'images/';
			ensureDirRecursive(dstImgRoot + 'stages/' + saveName);

			// deep-clone stageJson so we rewrite paths without mutating live references unexpectedly
			var exportJson:StageFile = cast tjson.TJSON.parse(Json.stringify(stageJson));
			var origDir:String = (exportJson.directory != null) ? exportJson.directory.trim() : '';
			var srcMod:String = (sourceMod != null) ? sourceMod.trim() : '';

			var imgRoots:Array<String> = [];
			inline function pushRoot(dir:String)
			{
				if (dir == null || dir.trim().length == 0) return;
				var n = dir.replace('\\', '/');
				if (!n.endsWith('/')) n += '/';
				if (FileSystem.exists(n) && FileSystem.isDirectory(n) && !imgRoots.contains(n))
					imgRoots.push(n);
			}

			#if MODS_ALLOWED
			pushRoot(Paths.mods('$exportMod/images/'));
			if (srcMod.length > 0 && srcMod != exportMod)
			{
				pushRoot(Paths.mods('$srcMod/images/'));
				pushRoot(Paths.mods('$srcMod/shared/images/'));
				pushRoot(Paths.mods('$srcMod/preload/images/'));
				pushRoot(Paths.mods('$srcMod/content/images/'));
			}
			pushRoot(Paths.mods('images/'));
			for (m in Mods.getModDirectories())
			{
				if (m == exportMod || m == srcMod) continue;
				pushRoot(Paths.mods('$m/images/'));
				pushRoot(Paths.mods('$m/shared/images/'));
			}
			#end
			if (origDir.length > 0)
			{
				pushRoot('assets/$origDir/images/');
				pushRoot('assets/full_game/$origDir/images/');
				pushRoot('assets/base_game/$origDir/images/');
			}
			pushRoot('assets/shared/images/');
			pushRoot('assets/base_game/shared/images/');
			pushRoot('assets/full_game/shared/images/');

			var embeddedAll:Array<String> = OpenFlAssets.list();
			var embeddedByLower:Map<String, String> = new Map();
			for (aid in embeddedAll)
			{
				if (aid != null && aid.length > 0)
					embeddedByLower.set(aid.toLowerCase(), aid);
			}

			function findEmbeddedIdForImage(relFile:String):Null<String>
			{
				var relLow = relFile.replace('\\', '/').toLowerCase();
				var directCands:Array<String> = [];
				if (origDir.length > 0)
				{
					directCands.push('assets/$origDir/images/$relLow'.toLowerCase());
					directCands.push('$origDir:assets/$origDir/images/$relLow'.toLowerCase());
				}
				directCands.push('assets/shared/images/$relLow'.toLowerCase());
				directCands.push('shared:assets/shared/images/$relLow'.toLowerCase());
				for (c in directCands)
					if (embeddedByLower.exists(c))
						return embeddedByLower.get(c);

				var suffix = '/images/' + relLow;
				for (aid in embeddedAll)
				{
					if (aid != null && aid.toLowerCase().endsWith(suffix))
						return aid;
				}
				return null;
			}

			function exportEmbeddedFile(assetId:String, dstPath:String):Bool
			{
				if (assetId == null) return false;
				try
				{
					var parent:String = Path.directory(dstPath);
					if (parent != null && parent.length > 0) ensureDirRecursive(parent);
					var bytes:Bytes = OpenFlAssets.getBytes(assetId);
					if (bytes != null && bytes.length > 0)
					{
						File.saveBytes(dstPath, bytes);
						return FileSystem.exists(dstPath);
					}
					var txt:String = OpenFlAssets.getText(assetId);
					if (txt != null && txt.length > 0)
					{
						File.saveContent(dstPath, txt);
						return FileSystem.exists(dstPath);
					}
				}
				catch (e:Dynamic)
				{
					trace('[StageAssetPicker] exportEmbeddedFile failed ($assetId): $e');
				}
				return false;
			}

			var keyMap:Map<String, String> = new Map();

			function bundleSingleImageKey(rawKey:String, isAnimateAtlas:Bool, objName:String):String
			{
				if (rawKey == null || rawKey.trim().length == 0) return rawKey;
				var normKey = rawKey.trim().replace('\\', '/');
				if (normKey.toLowerCase().endsWith('.png')) normKey = normKey.substr(0, normKey.length - 4);
				if (keyMap.exists(normKey)) return keyMap.get(normKey);

				var exportKey:String = buildExportImageKey(normKey, saveName);

				if (isAnimateAtlas)
				{
					var dstAtlasDir:String = dstImgRoot + exportKey;
					var bundledAtlas = false;

					for (r in imgRoots)
					{
						var foundAnimJson:String = findPathCaseInsensitive(r, normKey + '/Animation.json');
						if (foundAnimJson != null)
						{
							var srcAtlasDir:String = Path.directory(foundAnimJson);
							if (copyDirectoryRecursive(srcAtlasDir, dstAtlasDir) > 0)
							{
								bundledAtlas = true;
								break;
							}
						}
					}

					if (!bundledAtlas)
					{
						// search embedded OpenFL assets for <...>/images/<normKey>/
						var markerLow = ('/images/' + normKey + '/').toLowerCase();
						var extractedFiles = 0;
						for (aid in embeddedAll)
						{
							if (aid == null) continue;
							var aidLow = aid.toLowerCase();
							var idx:Int = aidLow.indexOf(markerLow);
							if (idx >= 0)
							{
								var relSub = aid.substr(idx + markerLow.length);
								if (relSub.length > 0 && exportEmbeddedFile(aid, dstAtlasDir + '/' + relSub))
									extractedFiles++;
							}
						}
						if (extractedFiles > 0) bundledAtlas = true;
					}

					if (bundledAtlas)
					{
						report.atlasesCopied++;
						keyMap.set(normKey, exportKey);
						return exportKey;
					}
					if (!report.missingImages.contains(normKey))
						report.missingImages.push(normKey);
					return rawKey;
				}

				// standard sprite / Sparrow / Packer / aseprite animatedSprite
				var dstBase:String = dstImgRoot + exportKey;
				var dstPng = dstBase + '.png';
				var pngBundled = false;
				var atlasBundled = false;

				// search disk roots (exportMod, sourceMod, global mods, other mods, base assets)
				for (r in imgRoots)
				{
					var foundPng:String = findPathCaseInsensitive(r, normKey + '.png');
					if (foundPng != null)
					{
						if (copyFileSafe(foundPng, dstPng))
						{
							pngBundled = true;
							var srcDirOfPng:String = Path.directory(foundPng);
							var pngLeafNoExt:String = Path.withoutExtension(Path.withoutDirectory(foundPng));
							for (ext in ['xml', 'txt', 'json'])
							{
								var comp:String = findPathCaseInsensitive(srcDirOfPng, pngLeafNoExt + '.' + ext);
								if (comp != null && copyFileSafe(comp, dstBase + '.' + ext))
									atlasBundled = true;
							}
							break;
						}
					}
				}

				if (!pngBundled)
				{
					var embPng:String = findEmbeddedIdForImage(normKey + '.png');
					if (embPng != null && exportEmbeddedFile(embPng, dstPng))
					{
						pngBundled = true;
						for (ext in ['xml', 'txt', 'json'])
						{
							var embComp:String = findEmbeddedIdForImage(normKey + '.' + ext);
							if (embComp != null && exportEmbeddedFile(embComp, dstBase + '.' + ext))
								atlasBundled = true;
						}
					}
				}

				// last-resort live bitmap fallback (guarantees whatever is visible on canvas is rescued)
				if (!pngBundled && liveSprites != null)
				{
					var liveSpr:FlxSprite = liveSprites.get(normKey);
					if (liveSpr == null && objName != null) liveSpr = liveSprites.get('__name__:' + objName);
					if (liveSpr != null && bakeLiveSpritePng(liveSpr, dstPng))
					{
						pngBundled = true;
						report.liveBitmapsBaked++;
					}
				}

				if (pngBundled)
				{
					report.imagesCopied++;
					if (atlasBundled) report.atlasesCopied++;
					keyMap.set(normKey, exportKey);
					return exportKey;
				}

				if (!report.missingImages.contains(normKey))
					report.missingImages.push(normKey);
				return rawKey;
			}

			// bundle all stage objects
			if (exportJson.objects != null)
			{
				for (obj in exportJson.objects)
				{
					if (obj == null) continue;
					var t:String = obj.type != null ? Std.string(obj.type) : '';
					if (StageData.reservedNames.contains(t)) continue;
					report.totalSprites++;
					if (t == 'square') continue;
					if (obj.image != null && Std.isOfType(obj.image, String))
					{
						var origKey:String = cast obj.image;
						var objName:String = obj.name != null ? Std.string(obj.name) : null;
						obj.image = bundleSingleImageKey(origKey, t == 'animateAtlas', objName);
					}
				}
			}

			// bundle any explicit preload image entries
			if (exportJson.preload != null)
			{
				var newPreload:Dynamic = {};
				for (field in Reflect.fields(exportJson.preload))
				{
					var val:Dynamic = Reflect.field(exportJson.preload, field);
					if (field.startsWith('images/'))
					{
						var subKey = field.substr('images/'.length);
						var mapped:String = bundleSingleImageKey(subKey, false, null);
						Reflect.setField(newPreload, 'images/' + mapped, val);
					}
					else
					{
						Reflect.setField(newPreload, field, val);
					}
				}
				exportJson.preload = newPreload;
			}

			// self-contained stage no longer needs legacy base-game directory pointer when all assets were bundled
			if (report.missingImages.length == 0)
				exportJson.directory = '';

			var jsonPath = modRoot + 'stages/' + saveName + '.json';
			File.saveContent(jsonPath, Json.stringify(exportJson, '\t'));

			if (!FileSystem.exists(jsonPath) || FileSystem.stat(jsonPath).size <= 0)
			{
				report.error = 'Stage JSON could not be verified on disk at:\n$jsonPath';
				return report;
			}

			ensureModEnabledInList(exportMod);

			report.exportedKeyMap = keyMap;
			report.jsonPath = jsonPath;
			report.displayPath = report.modDisplayRoot + 'stages/' + saveName + '.json';
			report.ok = true;
		}
		catch (e:Dynamic)
		{
			report.ok = false;
			report.error = 'Export error: $e';
		}
		return report;
		#end
	}

	public static function extractSparrowPrefixes(imageKey:String):Array<String>
	{
		var prefixes:Array<String> = [];
		if (imageKey == null || imageKey.trim().length == 0) return prefixes;
		try
		{
			var xmlPath:String = Paths.getPath('images/$imageKey.xml', TEXT, null, true);
			var raw:String = Paths.readText(xmlPath);
			if (raw == null || raw.trim().length == 0) return prefixes;
			var doc:Xml = Xml.parse(raw);
			var root:Xml = doc.firstElement();
			if (root == null) return prefixes;
			var seen:Map<String, Bool> = new Map();
			for (node in root.elementsNamed('SubTexture'))
			{
				var name:String = node.get('name');
				if (name == null || name.length == 0) continue;
				var pref = ~/(\d{2,5})$/.replace(name, '');
				if (pref.length == 0) pref = name;
				if (!seen.exists(pref))
				{
					seen.set(pref, true);
					prefixes.push(pref);
				}
			}
		}
		catch (_:Dynamic) {}
		return prefixes;
	}
}
