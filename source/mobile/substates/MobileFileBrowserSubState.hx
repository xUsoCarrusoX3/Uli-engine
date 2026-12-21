package mobile.substates;

import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;
import lime.ui.FileDialogType;
import openfl.net.FileFilter;
import flixel.FlxCamera;
import flixel.FlxSubState;
import flixel.group.FlxSpriteGroup;
import flixel.math.FlxMath;
import backend.ui.PsychUIButton;
import backend.ui.PsychUIInputText;
#if mobile
import mobile.StorageUtil;
#end

private typedef FileBrowserEntry =
{
	var name:String;
	var fullPath:String;
	var isDir:Bool;
}

class MobileFileBrowserSubState extends MusicBeatSubstate
{
	static inline var PANEL_X:Float = 120;
	static inline var PANEL_Y:Float = 46;
	static inline var PANEL_W:Float = 1040;
	static inline var PANEL_H:Float = 628;
	static inline var ROW_H:Float = 42;
	static inline var LIST_Y:Float = 166;
	static inline var LIST_H:Float = 356;

	var mode:FileDialogType;
	var curDir:String;
	var defaultName:String;
	var titleText:String;
	var allowedExts:Array<String> = [];
	var useFilter:Bool = true;
	var dataToSave:String;
	var onConfirm:String->Void;
	var onCancelCb:Void->Void;

	var overlayCam:FlxCamera;
	var _savedParentPersistentUpdate:Bool = false;
	var _mouseWasVisible:Bool = false;

	var pathLabel:FlxText;
	var filterBtn:PsychUIButton;
	var newFolderBtn:PsychUIButton;
	var listContainer:FlxSpriteGroup;
	var rowBgs:Array<FlxSprite> = [];
	var rowTexts:Array<FlxText> = [];
	var entries:Array<FileBrowserEntry> = [];
	var selectedIdx:Int = -1;
	var lastTapIdx:Int = -1;
	var lastTapTime:Float = 0;

	var scrollY:Float = 0;
	var maxScrollY:Float = 0;
	var swipeActive:Bool = false;
	var swipeMoved:Bool = false;
	var swipeStartY:Float = 0;
	var swipeLastY:Float = 0;

	var nameInput:PsychUIInputText;
	var statusText:FlxText;
	var confirmBtn:PsychUIButton;
	var newFolderMode:Bool = false;
	var newFolderBtnCancel:PsychUIButton;

	var _finished:Bool = false;
	var _resultPath:String = null;

	public function new(mode:FileDialogType, ?startDir:String, ?defaultName:String, ?title:String, ?filters:Array<FileFilter>, ?dataToSave:String, onConfirm:String->Void, ?onCancelCb:Void->Void)
	{
		super();
		this.mode = mode;
		this.defaultName = (defaultName != null && defaultName.trim().length > 0) ? Path.withoutDirectory(defaultName.replace('\\', '/')) : '';
		this.titleText = (title != null && title.trim().length > 0) ? title : switch (mode)
		{
			case SAVE: 'Save File';
			case OPEN_DIRECTORY: 'Select Folder';
			default: 'Open File';
		};
		this.dataToSave = dataToSave;
		this.onConfirm = onConfirm;
		this.onCancelCb = onCancelCb;

		parseFilters(filters);
		curDir = resolveInitialDir(startDir, defaultName);
	}

	function parseFilters(?filters:Array<FileFilter>)
	{
		if (filters == null) return;
		for (f in filters)
		{
			if (f == null || f.extension == null) continue;
			for (raw in f.extension.split(';'))
			{
				for (part in raw.split(','))
				{
					var ext = part.trim().toLowerCase();
					if (ext.startsWith('*.')) ext = ext.substr(2);
					else if (ext.startsWith('.')) ext = ext.substr(1);
					if (ext.length > 0 && ext != '*' && !allowedExts.contains(ext))
						allowedExts.push(ext);
				}
			}
		}
	}

	static function normalizeDir(p:String):String
	{
		if (p == null || p.length == 0) return '';
		p = p.replace('\\', '/');
		while (p.length > 1 && p.endsWith('/'))
			p = p.substr(0, p.length - 1);
		return p + '/';
	}

	static function getRootStorageDir():String
	{
		#if mobile
		return normalizeDir(StorageUtil.getStorageDirectory());
		#else
		return normalizeDir(Sys.getCwd());
		#end
	}

	function resolveInitialDir(?startDir:String, ?defaultPath:String):String
	{
		var candidates:Array<String> = [];
		if (defaultPath != null && (defaultPath.contains('/') || defaultPath.contains('\\')))
		{
			var d = Path.directory(defaultPath.replace('\\', '/'));
			if (d != null && d.length > 0) candidates.push(d);
		}
		if (startDir != null && startDir.length > 0)
			candidates.push(startDir);

		var base:String = getRootStorageDir();
		if (Mods.currentModDirectory != null && Mods.currentModDirectory.length > 0)
			candidates.push(base + 'mods/' + Mods.currentModDirectory);
		candidates.push(base + 'mods');
		candidates.push(base);

		for (c in candidates)
		{
			var dir = normalizeDir(c);
			try
			{
				if (FileSystem.exists(dir) && FileSystem.isDirectory(dir))
					return dir;
			}
			catch (_:Dynamic) {}
		}
		return normalizeDir(Sys.getCwd());
	}

	override function create()
	{
		super.create();

		if (_parentState != null)
		{
			_savedParentPersistentUpdate = _parentState.persistentUpdate;
			_parentState.persistentUpdate = false;
		}
		_mouseWasVisible = FlxG.mouse.visible;
		FlxG.mouse.visible = true;

		overlayCam = new FlxCamera();
		overlayCam.bgColor = FlxColor.TRANSPARENT;
		FlxG.cameras.add(overlayCam, false);
		this.cameras = [overlayCam];

		var dim = new FlxSprite().makeGraphic(FlxG.width, FlxG.height, 0xCC000000);
		dim.scrollFactor.set();
		dim.cameras = [overlayCam];
		add(dim);

		var border = new FlxSprite(PANEL_X - 2, PANEL_Y - 2).makeGraphic(Std.int(PANEL_W + 4), Std.int(PANEL_H + 4), 0xFF3E3E3E);
		border.scrollFactor.set();
		border.cameras = [overlayCam];
		add(border);

		var bg = new FlxSprite(PANEL_X, PANEL_Y).makeGraphic(Std.int(PANEL_W), Std.int(PANEL_H), 0xFF242424);
		bg.scrollFactor.set();
		bg.cameras = [overlayCam];
		add(bg);

		var headerBg = new FlxSprite(PANEL_X, PANEL_Y).makeGraphic(Std.int(PANEL_W), 50, 0xFF303030);
		headerBg.scrollFactor.set();
		headerBg.cameras = [overlayCam];
		add(headerBg);

		var titleObj = new FlxText(PANEL_X + 18, PANEL_Y + 12, PANEL_W - 220, titleText, 22);
		titleObj.setFormat(Paths.font('vcr.ttf'), 22, FlxColor.WHITE, LEFT, OUTLINE, FlxColor.BLACK);
		titleObj.scrollFactor.set();
		titleObj.cameras = [overlayCam];
		add(titleObj);

		var closeBtn = new PsychUIButton(PANEL_X + PANEL_W - 110, PANEL_Y + 9, 'CANCEL', function() cancelDialog(), 96, 32);
		closeBtn.normalStyle.bgColor = 0xFFB03A3A;
		closeBtn.normalStyle.textColor = FlxColor.WHITE;
		closeBtn.scrollFactor.set();
		closeBtn.cameras = [overlayCam];
		add(closeBtn);

		var navY:Float = PANEL_Y + 58;
		var upBtn = new PsychUIButton(PANEL_X + 14, navY, '.. UP', function() navigateUp(), 86, 36);
		upBtn.scrollFactor.set();
		upBtn.cameras = [overlayCam];
		add(upBtn);

		var modsBtn = new PsychUIButton(PANEL_X + 108, navY, 'MODS', function() {
			var mDir = getRootStorageDir() + 'mods/';
			if (!FileSystem.exists(mDir)) mDir = getRootStorageDir();
			loadDirectory(mDir);
		}, 80, 36);
		modsBtn.scrollFactor.set();
		modsBtn.cameras = [overlayCam];
		add(modsBtn);

		var homeBtn = new PsychUIButton(PANEL_X + 196, navY, 'ROOT', function() {
			loadDirectory(getRootStorageDir());
		}, 80, 36);
		homeBtn.scrollFactor.set();
		homeBtn.cameras = [overlayCam];
		add(homeBtn);

		if (allowedExts.length > 0 && mode != OPEN_DIRECTORY)
		{
			filterBtn = new PsychUIButton(PANEL_X + PANEL_W - 150, navY, 'FILTER: ON', function() {
				useFilter = !useFilter;
				filterBtn.label = useFilter ? 'FILTER: ON' : 'FILTER: ALL';
				loadDirectory(curDir);
			}, 136, 36);
			filterBtn.scrollFactor.set();
			filterBtn.cameras = [overlayCam];
			add(filterBtn);
		}

		if (mode == SAVE || mode == OPEN_DIRECTORY)
		{
			var nfX:Float = (filterBtn != null) ? (PANEL_X + PANEL_W - 294) : (PANEL_X + PANEL_W - 150);
			newFolderBtn = new PsychUIButton(nfX, navY, '+ FOLDER', function() {
				if (nameInput == null) return;
				newFolderMode = true;
				statusText.text = 'Type new folder name below and tap CREATE:';
				nameInput.text = 'new_folder';
				confirmBtn.label = 'CREATE';
				if (newFolderBtnCancel != null) newFolderBtnCancel.visible = true;
			}, 136, 36);
			newFolderBtn.scrollFactor.set();
			newFolderBtn.cameras = [overlayCam];
			add(newFolderBtn);
		}

		pathLabel = new FlxText(PANEL_X + 16, navY + 42, PANEL_W - 32, curDir, 15);
		pathLabel.setFormat(Paths.font('vcr.ttf'), 15, 0xFF9AC7FF, LEFT);
		pathLabel.scrollFactor.set();
		pathLabel.cameras = [overlayCam];
		add(pathLabel);

		var listBg = new FlxSprite(PANEL_X + 14, LIST_Y).makeGraphic(Std.int(PANEL_W - 28), Std.int(LIST_H), 0xFF1A1A1A);
		listBg.scrollFactor.set();
		listBg.cameras = [overlayCam];
		add(listBg);

		listContainer = new FlxSpriteGroup();
		listContainer.cameras = [overlayCam];
		add(listContainer);

		var footerY:Float = LIST_Y + LIST_H + 14;
		if (mode == SAVE || mode == OPEN_DIRECTORY)
		{
			var nameLbl = new FlxText(PANEL_X + 16, footerY + 6, 110, (mode == SAVE ? 'File name:' : 'Name / Subdir:'), 15);
			nameLbl.setFormat(Paths.font('vcr.ttf'), 15, FlxColor.WHITE, LEFT);
			nameLbl.scrollFactor.set();
			nameLbl.cameras = [overlayCam];
			add(nameLbl);

			nameInput = new PsychUIInputText(PANEL_X + 132, footerY, Std.int(PANEL_W - 440), defaultName, 16);
			nameInput.scrollFactor.set();
			nameInput.cameras = [overlayCam];
			if (mode == OPEN_DIRECTORY)
				nameInput.visible = false;
			add(nameInput);
			if (mode == OPEN_DIRECTORY)
				nameLbl.visible = false;

			newFolderBtnCancel = new PsychUIButton(PANEL_X + PANEL_W - 436, footerY, 'BACK', function() {
				exitNewFolderMode();
			}, 90, 36);
			newFolderBtnCancel.visible = false;
			newFolderBtnCancel.scrollFactor.set();
			newFolderBtnCancel.cameras = [overlayCam];
			add(newFolderBtnCancel);
		}

		statusText = new FlxText(PANEL_X + 16, footerY + 44, PANEL_W - 320, '', 14);
		statusText.setFormat(Paths.font('vcr.ttf'), 14, 0xFFFFD27D, LEFT);
		statusText.scrollFactor.set();
		statusText.cameras = [overlayCam];
		add(statusText);

		var confirmLabel:String = switch (mode)
		{
			case SAVE: 'SAVE';
			case OPEN_DIRECTORY: 'SELECT FOLDER';
			default: 'OPEN';
		};
		confirmBtn = new PsychUIButton(PANEL_X + PANEL_W - 196, footerY, confirmLabel, function() onConfirmPressed(), 182, 42);
		confirmBtn.normalStyle.bgColor = 0xFF2B8A4E;
		confirmBtn.normalStyle.textColor = FlxColor.WHITE;
		confirmBtn.scrollFactor.set();
		confirmBtn.cameras = [overlayCam];
		add(confirmBtn);

		loadDirectory(curDir);
	}

	function exitNewFolderMode()
	{
		newFolderMode = false;
		if (newFolderBtnCancel != null) newFolderBtnCancel.visible = false;
		if (confirmBtn != null)
			confirmBtn.label = (mode == SAVE ? 'SAVE' : 'SELECT FOLDER');
		if (nameInput != null)
		{
			nameInput.text = (mode == SAVE) ? defaultName : '';
			nameInput.visible = (mode == SAVE);
		}
		if (statusText != null) statusText.text = '';
	}

	function navigateUp()
	{
		var clean = curDir;
		while (clean.length > 1 && clean.endsWith('/'))
			clean = clean.substr(0, clean.length - 1);
		var parent = Path.directory(clean);
		if (parent == null || parent.length == 0)
			parent = '/';
		parent = normalizeDir(parent);
		try
		{
			if (FileSystem.exists(parent) && FileSystem.isDirectory(parent))
				loadDirectory(parent);
		}
		catch (_:Dynamic) {}
	}

	function matchesFilter(name:String):Bool
	{
		if (!useFilter || allowedExts.length == 0) return true;
		var ext = Path.extension(name).toLowerCase();
		return allowedExts.contains(ext);
	}

	function loadDirectory(dir:String)
	{
		curDir = normalizeDir(dir);
		if (pathLabel != null) pathLabel.text = curDir;
		selectedIdx = -1;
		scrollY = 0;

		var dirs:Array<FileBrowserEntry> = [];
		var files:Array<FileBrowserEntry> = [];
		try
		{
			var raw = FileSystem.readDirectory(curDir);
			for (name in raw)
			{
				if (name.startsWith('.')) continue;
				var full = curDir + name;
				var isDir = false;
				try { isDir = FileSystem.isDirectory(full); } catch (_:Dynamic) { continue; }
				if (isDir)
					dirs.push({name: name, fullPath: normalizeDir(full), isDir: true});
				else if (mode != OPEN_DIRECTORY && matchesFilter(name))
					files.push({name: name, fullPath: full, isDir: false});
			}
			dirs.sort((a, b) -> Reflect.compare(a.name.toLowerCase(), b.name.toLowerCase()));
			files.sort((a, b) -> Reflect.compare(a.name.toLowerCase(), b.name.toLowerCase()));
		}
		catch (e:Dynamic)
		{
			if (statusText != null) statusText.text = 'Cannot read folder: $e';
		}

		entries = dirs.concat(files);
		rebuildRows();
	}

	function rebuildRows()
	{
		for (r in rowBgs) listContainer.remove(r, true);
		for (t in rowTexts) listContainer.remove(t, true);
		rowBgs = [];
		rowTexts = [];

		var listW = Std.int(PANEL_W - 28);
		for (i in 0...entries.length)
		{
			var e = entries[i];
			var rowBg = new FlxSprite(PANEL_X + 14, LIST_Y + i * ROW_H).makeGraphic(listW, Std.int(ROW_H - 2), 0xFF242424);
			rowBg.scrollFactor.set();
			rowBg.cameras = [overlayCam];
			listContainer.add(rowBg);
			rowBgs.push(rowBg);

			var prefix = e.isDir ? '[DIR] ' : '      ';
			var txt = new FlxText(PANEL_X + 26, LIST_Y + i * ROW_H + 10, listW - 24, prefix + e.name, 16);
			txt.setFormat(Paths.font('vcr.ttf'), 16, e.isDir ? 0xFFFFD86B : FlxColor.WHITE, LEFT);
			txt.scrollFactor.set();
			txt.cameras = [overlayCam];
			listContainer.add(txt);
			rowTexts.push(txt);
		}

		maxScrollY = Math.max(0, entries.length * ROW_H - LIST_H);
		refreshRowVisibility();
	}

	function refreshRowVisibility()
	{
		for (i in 0...entries.length)
		{
			var y:Float = LIST_Y + i * ROW_H - scrollY;
			var inBounds = (y + ROW_H > LIST_Y && y < LIST_Y + LIST_H);
			var bg = rowBgs[i];
			var txt = rowTexts[i];
			bg.y = y;
			txt.y = y + 10;
			bg.visible = inBounds;
			txt.visible = inBounds;
			bg.color = (i == selectedIdx) ? 0xFF0D84FF : (i % 2 == 0 ? 0xFF2A2A2A : 0xFF242424);
		}
	}

	function onRowActivated(idx:Int)
	{
		if (idx < 0 || idx >= entries.length) return;
		var entry = entries[idx];
		if (entry.isDir)
		{
			loadDirectory(entry.fullPath);
			return;
		}

		selectedIdx = idx;
		refreshRowVisibility();
		if (mode == SAVE && nameInput != null)
		{
			nameInput.text = entry.name;
			defaultName = entry.name;
			var now = haxe.Timer.stamp();
			if (lastTapIdx == idx && now - lastTapTime < 0.45)
				onConfirmPressed();
			lastTapIdx = idx;
			lastTapTime = now;
		}
		else if (mode == OPEN)
		{
			var now = haxe.Timer.stamp();
			if (lastTapIdx == idx && now - lastTapTime < 0.45)
				onConfirmPressed();
			else if (statusText != null)
				statusText.text = 'Selected: ${entry.name} (tap again or tap OPEN)';
			lastTapIdx = idx;
			lastTapTime = now;
		}
	}

	function onConfirmPressed()
	{
		if (newFolderMode && nameInput != null)
		{
			var folderName = nameInput.text.trim();
			if (folderName.length == 0)
			{
				statusText.text = 'Enter a folder name first.';
				return;
			}
			var target = curDir + folderName + '/';
			try
			{
				if (!FileSystem.exists(target)) FileSystem.createDirectory(target);
				exitNewFolderMode();
				loadDirectory(target);
			}
			catch (e:Dynamic)
			{
				statusText.text = 'Error creating folder: $e';
			}
			return;
		}

		switch (mode)
		{
			case OPEN, OPEN_MULTIPLE:
				if (selectedIdx < 0 || selectedIdx >= entries.length || entries[selectedIdx].isDir)
				{
					statusText.text = 'Select a file first.';
					return;
				}
				finishWithResult(entries[selectedIdx].fullPath);

			case OPEN_DIRECTORY:
				finishWithResult(curDir);

			case SAVE:
				var fname:String = (nameInput != null) ? nameInput.text.trim() : defaultName;
				if (fname == null || fname.length == 0)
				{
					statusText.text = 'Enter a file name first.';
					return;
				}
				if (allowedExts.length > 0 && Path.extension(fname).length == 0)
					fname += '.' + allowedExts[0];
				var outPath:String = curDir + fname;
				try
				{
					var parentDir = Path.directory(outPath);
					if (parentDir != null && parentDir.length > 0 && !FileSystem.exists(parentDir))
						FileSystem.createDirectory(parentDir);
					File.saveContent(outPath, dataToSave != null ? dataToSave : '');
					finishWithResult(outPath);
				}
				catch (e:Dynamic)
				{
					statusText.text = 'Failed to save: $e';
				}
		}
	}

	function finishWithResult(path:String)
	{
		if (_finished) return;
		_finished = true;
		_resultPath = path;
		var cb = onConfirm;
		this.closeCallback = function()
		{
			if (cb != null) cb(_resultPath);
		};
		close();
	}

	function cancelDialog()
	{
		if (_finished) return;
		_finished = true;
		var cb = onCancelCb;
		this.closeCallback = function()
		{
			if (cb != null) cb();
		};
		close();
	}

	override function update(elapsed:Float)
	{
		super.update(elapsed);

		if (FlxG.keys.justPressed.ESCAPE #if android || FlxG.android.justReleased.BACK #end)
		{
			cancelDialog();
			return;
		}

		var pos = FlxG.mouse.getScreenPosition(overlayCam);
		var inList = (pos.x >= PANEL_X + 14 && pos.x <= PANEL_X + PANEL_W - 14 && pos.y >= LIST_Y && pos.y <= LIST_Y + LIST_H);

		if (FlxG.mouse.wheel != 0 && inList)
		{
			scrollY = FlxMath.bound(scrollY - FlxG.mouse.wheel * 48, 0, maxScrollY);
			refreshRowVisibility();
		}

		if (FlxG.mouse.justPressed && inList)
		{
			swipeActive = true;
			swipeMoved = false;
			swipeStartY = pos.y;
			swipeLastY = pos.y;
		}
		else if (FlxG.mouse.pressed && swipeActive)
		{
			var dy = pos.y - swipeLastY;
			swipeLastY = pos.y;
			if (Math.abs(pos.y - swipeStartY) > 10)
			{
				swipeMoved = true;
				scrollY = FlxMath.bound(scrollY - dy, 0, maxScrollY);
				refreshRowVisibility();
			}
		}
		else if (FlxG.mouse.justReleased && swipeActive)
		{
			swipeActive = false;
			if (!swipeMoved && inList)
			{
				var relY:Float = pos.y - LIST_Y + scrollY;
				var idx = Math.floor(relY / ROW_H);
				onRowActivated(idx);
			}
		}
	}

	override function destroy()
	{
		if (_parentState != null)
			_parentState.persistentUpdate = _savedParentPersistentUpdate;
		FlxG.mouse.visible = _mouseWasVisible;
		if (overlayCam != null)
		{
			FlxG.cameras.remove(overlayCam, true);
			overlayCam = null;
		}
		super.destroy();
	}
}
