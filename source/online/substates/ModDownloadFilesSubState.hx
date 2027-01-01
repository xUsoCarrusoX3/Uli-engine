package online.substates;

import backend.ModImporter;
import backend.ui.MiuixUI;
import backend.ui.MiuixUI.MiuixButton;
import backend.ui.MiuixUI.MiuixProgressBar;
import flixel.FlxCamera;
import flixel.FlxG;
import flixel.FlxSprite;
import flixel.group.FlxGroup;
import flixel.text.FlxText;
import flixel.util.FlxColor;
import online.mods.GameBananaClient;
import online.mods.GameBananaClient.GBDownloadPage;
import online.mods.GameBananaClient.GBDownloadTask;
import online.mods.GameBananaClient.GBDriveFolderEntry;

using StringTools;

/**
 * Miuix translucent modal for downloading mods from catalog pages or Google Drive mirror links.
 */
class ModDownloadFilesSubState extends MusicBeatSubstate
{
	var _modId:Int;
	var _modTitle:String;
	var _modUrl:String;
	var _openLinkUrl:String;
	var _isDrive:Bool = false;
	var _isDriveFolder:Bool = false;
	var _isMediaFire:Bool = false;
	var _mfActive:Bool = false;
	var _mfUrl:String = '';
	var _mfTitle:String = '';
	var _mfSessionDir:String = '';
	var _mfWatchDir:String = '';
	var _mfPollTimer:Float = 0;
	var _mfCandidatePath:String = '';
	var _mfCandidateSize:Float = -1;
	var _mfCandidateStable:Int = 0;
	var _mfPartialSize:Float = -1;
	var _mfPartialStamp:Float = 0;
	var _mfImported:Bool = false;
	var _mfInfoTxt:FlxText = null;
	var _loadedPage:GBDownloadPage = null;
	var _folderStack:Array<{url:String, title:String}> = [];
	var _onInstalled:String->Void;
	var _onFailed:String->Void;
	var _saveHostUrl:String = '';
	var _saveUrlContains:String = '';
	var _capturedExternalUrl:String = '';

	var _camModal:FlxCamera;
	var _headerTitleTxt:FlxText;
	var _listGroup:FlxGroup;
	var _statusTxt:FlxText;
	var _progressGroup:FlxGroup;
	var _progressBar:MiuixProgressBar;
	var _progressTxt:FlxText;
	var _bgBtn:MiuixButton;
	var _cancelBtn:MiuixButton;
	var _openBtn:MiuixButton;
	var _closeBtn:MiuixButton;
	var _navBackBtn:MiuixButton;

	var _activeTask:GBDownloadTask = null;
	var _closing:Bool = false;
	var _failNotified:Bool = false;
	var _panelX:Float = 0;
	var _panelY:Float = 0;
	var _panelW:Int = 760;
	var _panelH:Int = 520;

	public function new(modId:Int, modTitle:String, modUrl:String, ?onInstalled:String->Void, ?onFailed:String->Void, ?saveHostUrl:String = '', ?saveUrlContains:String = '')
	{
		super();
		_modId = modId;
		_saveHostUrl = saveHostUrl != null ? saveHostUrl.trim() : '';
		_saveUrlContains = saveUrlContains != null ? saveUrlContains.trim() : '';
		var cleanExt = GameBananaClient.isExternalBrowserMirrorUrl(modUrl) ? GameBananaClient.sanitizeExternalMirrorUrl(modUrl) : '';
		var cleanFolder = GameBananaClient.sanitizeGoogleDriveFolderUrl(modUrl);
		_isMediaFire = (cleanExt.length > 0);
		_isDriveFolder = (!_isMediaFire && cleanFolder.length > 0);
		if (_isMediaFire)
		{
			_modUrl = cleanExt;
			_openLinkUrl = cleanExt;
			_isDrive = false;
		}
		else if (_isDriveFolder)
		{
			_modUrl = cleanFolder;
			_openLinkUrl = cleanFolder;
			_isDrive = false;
		}
		else
		{
			_modUrl = GameBananaClient.sanitizeMirrorUrl(modUrl);
			_isDrive = GameBananaClient.isGoogleDriveUrl(_modUrl);
			if (!_isDrive && _modUrl.length == 0 && modId > 0)
				_modUrl = GameBananaClient.MOD_URL_PREFIX + modId;
			_openLinkUrl = _modUrl;
		}
		var extLabel = _isMediaFire ? (GameBananaClient.getMirrorHostLabel(_modUrl) + ' (Beta)') : '';
		_modTitle = (modTitle != null && modTitle.trim().length > 0) ? modTitle.trim() : (_isMediaFire ? extLabel : (_isDriveFolder ? 'Google Drive Folder' : (_isDrive ? 'Google Drive Mirror' : 'Mod #$modId')));
		_onInstalled = onInstalled;
		_onFailed = onFailed;
	}

	function makeFrosted(x:Float, y:Float, w:Int, h:Int, radius:Float, tint:Int, rim:Int):FlxSprite
	{
		var sp = new FlxSprite(x, y);
		sp.loadGraphic(MiuixUI.makeRoundedBitmap(w, h, tint, radius, rim, 1.0));
		sp.antialiasing = true;
		sp.scrollFactor.set();
		sp.cameras = [_camModal];
		return sp;
	}

	override function create()
	{
		super.create();

		_camModal = new FlxCamera();
		_camModal.bgColor.alpha = 0;
		FlxG.cameras.add(_camModal, false);

		var backdrop = new FlxSprite().makeGraphic(1, 1, FlxColor.BLACK);
		backdrop.scale.set(FlxG.width, FlxG.height);
		backdrop.updateHitbox();
		backdrop.alpha = MiuixUI.isDarkMode ? 0.62 : 0.36;
		backdrop.scrollFactor.set();
		backdrop.cameras = [_camModal];
		add(backdrop);

		_panelX = Math.floor((FlxG.width - _panelW) * 0.5);
		_panelY = Math.floor((FlxG.height - _panelH) * 0.5);

		var panelTint = MiuixUI.isDarkMode ? 0xD8141824 : 0xEBFFFFFF;
		var rowTint = MiuixUI.isDarkMode ? 0xB01D2332 : 0xDDF4F7FB;
		var rimCol = MiuixUI.isDarkMode ? 0x34FFFFFF : 0x24000000;

		add(makeFrosted(_panelX, _panelY, _panelW, _panelH, 20, panelTint, rimCol));
		add(makeFrosted(_panelX + 1, _panelY + 1, _panelW - 2, 50, 19, rowTint, 0));

		var hdrLine = new FlxSprite(_panelX, _panelY + 50).makeGraphic(_panelW, 1, rimCol);
		hdrLine.scrollFactor.set();
		hdrLine.cameras = [_camModal];
		add(hdrLine);

		_headerTitleTxt = MiuixUI.makeText(_panelX + 20, _panelY + 15, _panelW - 260, _modTitle, 16, MiuixUI.COL_ON_SURFACE, true, LEFT, _camModal);
		add(_headerTitleTxt);

		_navBackBtn = new MiuixButton(
			_panelX + _panelW - 236, _panelY + 11, 72, 28,
			'< Back',
			function() { navigateBack(); },
			MiuixUI.isDarkMode ? 0x2CFFFFFF : 0x18000000, MiuixUI.COL_PRIMARY, MiuixUI.COL_ON_SURFACE, 9, 11, _camModal
		);
		_navBackBtn.visible = _navBackBtn.active = false;
		add(_navBackBtn);

		_openBtn = new MiuixButton(
			_panelX + _panelW - 156, _panelY + 11, 108, 28,
			'Open Link',
			function() {
				if (_isMediaFire && _mfSessionDir.length > 0)
					GameBananaClient.reopenIsolatedMirrorBrowser(_mfUrl, _mfSessionDir);
				else if (_openLinkUrl.length > 0)
					CoolUtil.browserLoad(_openLinkUrl);
			},
			MiuixUI.isDarkMode ? 0x2CFFFFFF : 0x18000000, MiuixUI.COL_PRIMARY, MiuixUI.COL_ON_SURFACE, 9, 11, _camModal
		);
		add(_openBtn);

		_closeBtn = new MiuixButton(
			_panelX + _panelW - 40, _panelY + 11, 28, 28,
			'X',
			function() { closeModal(); },
			MiuixUI.isDarkMode ? 0x2CFFFFFF : 0x18000000, MiuixUI.COL_ERROR, MiuixUI.COL_ON_SURFACE, 9, 12, _camModal
		);
		add(_closeBtn);

		_statusTxt = MiuixUI.makeText(_panelX + 24, _panelY + 66, _panelW - 48, _isDriveFolder ? 'Loading Google Drive folder...' : (_isDrive ? 'Ready to download from Google Drive mirror...' : 'Loading mirror files...'), 13, MiuixUI.COL_SUMMARY, false, LEFT, _camModal);
		add(_statusTxt);

		_listGroup = new FlxGroup();
		add(_listGroup);

		// Bottom download progress bar (continues in background when closed)
		_progressGroup = new FlxGroup();
		add(_progressGroup);
		_progressGroup.add(makeFrosted(_panelX + 18, _panelY + _panelH - 74, _panelW - 36, 58, 14, rowTint, rimCol));
		_progressTxt = MiuixUI.makeText(_panelX + 32, _panelY + _panelH - 65, _panelW - 266, '', 12, MiuixUI.COL_ON_SURFACE, true, LEFT, _camModal);
		_progressGroup.add(_progressTxt);
		_progressBar = new MiuixProgressBar(_panelX + 32, _panelY + _panelH - 36, _panelW - 266, 10, MiuixUI.COL_PRIMARY, _camModal);
		_progressGroup.add(_progressBar);

		_bgBtn = new MiuixButton(
			_panelX + _panelW - 224, _panelY + _panelH - 59, 102, 30,
			'Background',
			function() { closeModal(); },
			MiuixUI.isDarkMode ? 0x2CFFFFFF : 0x18000000, MiuixUI.COL_PRIMARY, MiuixUI.COL_ON_SURFACE, 9, 10, _camModal
		);
		_progressGroup.add(_bgBtn);

		_cancelBtn = new MiuixButton(
			_panelX + _panelW - 114, _panelY + _panelH - 59, 82, 30,
			'Cancel',
			function() {
				if (_activeTask != null && !_activeTask.done)
					_activeTask.cancel();
				else
					closeModal();
			},
			MiuixUI.COL_ERROR_BG, MiuixUI.COL_ERROR, MiuixUI.COL_ERROR_TXT, 9, 11, _camModal
		);
		_progressGroup.add(_cancelBtn);
		_progressGroup.visible = false;

		var existing = GameBananaClient.findTaskByModUrl(_modUrl);
		if (existing != null)
		{
			_activeTask = existing;
			_progressGroup.visible = true;
		}

		if (_isMediaFire)
		{
			startMediaFireAssist(_modUrl, _modTitle, false);
			return;
		}

		if (_isDriveFolder)
		{
			loadDriveFolder(_modUrl, _modTitle, false);
			return;
		}

		if (_isDrive)
		{
			populateDriveFile();
			if (_activeTask == null)
				startDriveDownload();
			return;
		}

		GameBananaClient.getModDownloads(_modId, function(page:GBDownloadPage, err:String) {
			if (_closing) return;
			if (err != null || page == null)
			{
				_statusTxt.text = 'Failed to fetch files: ' + (err != null ? err : 'Unknown error');
				_statusTxt.color = MiuixUI.COL_ERROR;
				notifyFailure(err != null ? err : 'Mirror unavailable');
				return;
			}
			if (page.trashed || page.withheld)
			{
				_statusTxt.text = 'This mirror item is unavailable or removed.';
				_statusTxt.color = MiuixUI.COL_ERROR;
				notifyFailure('Mirror unavailable');
				return;
			}
			_loadedPage = page;
			populateFiles(page);
		});
	}

	function notifyFailure(reason:String)
	{
		if (_failNotified) return;
		_failNotified = true;
		var cb = _onFailed;
		if (cb != null) cb(reason);
	}

	function populateDriveFile()
	{
		_listGroup.clear();
		_statusTxt.visible = false;
		var rx:Float = _panelX + 20;
		var ry:Float = _panelY + 66;
		var rowW:Int = _panelW - 40;
		var rowTint = MiuixUI.isDarkMode ? 0xB01D2332 : 0xDDF4F7FB;
		var rimCol = MiuixUI.isDarkMode ? 0x2CFFFFFF : 0x20000000;

		_listGroup.add(MiuixUI.makeText(rx, ry, rowW, 'GOOGLE DRIVE MIRROR', 11, MiuixUI.COL_SUMMARY, true, LEFT, _camModal));
		ry += 24;
		_listGroup.add(makeFrosted(rx, ry, rowW, 64, 12, rowTint, rimCol));
		_listGroup.add(MiuixUI.makeText(rx + 16, ry + 11, rowW - 140, _modTitle, 13, MiuixUI.COL_ON_SURFACE, true, LEFT, _camModal));
		_listGroup.add(MiuixUI.makeText(rx + 16, ry + 33, rowW - 140, 'Direct archive download via Google Drive', 11, MiuixUI.COL_SUMMARY, false, LEFT, _camModal));
		_listGroup.add(new MiuixButton(
			rx + rowW - 110, ry + 17, 96, 30,
			'Download',
			function() { startDriveDownload(); },
			MiuixUI.COL_PRIMARY, MiuixUI.COL_PRIMARY_HOVER, FlxColor.WHITE, 9, 11, _camModal
		));
	}

	function populateFiles(page:GBDownloadPage)
	{
		_listGroup.clear();
		_statusTxt.visible = false;

		var ry:Float = _panelY + 64;
		var rowW:Int = _panelW - 40;
		var rx:Float = _panelX + 20;
		var rowTint = MiuixUI.isDarkMode ? 0xB01D2332 : 0xDDF4F7FB;
		var rimCol = MiuixUI.isDarkMode ? 0x2CFFFFFF : 0x20000000;

		_listGroup.add(MiuixUI.makeText(rx, ry, rowW, 'MAIN FILES', 11, MiuixUI.COL_SUMMARY, true, LEFT, _camModal));
		ry += 22;

		if (page.files.length == 0)
		{
			_listGroup.add(MiuixUI.makeText(rx, ry, rowW, 'No main archive files listed.', 12, MiuixUI.COL_SUMMARY, false, LEFT, _camModal));
			ry += 30;
		}
		else
		{
			var shown = 0;
			for (f in page.files)
			{
				if (shown >= 6) break;
				shown++;
				var rowH = 54;
				_listGroup.add(makeFrosted(rx, ry, rowW, rowH, 12, f.supported ? rowTint : 0x6612151E, rimCol));

				var nameCol = f.supported ? MiuixUI.COL_ON_SURFACE : MiuixUI.COL_SUMMARY;
				_listGroup.add(MiuixUI.makeText(rx + 14, ry + 8, rowW - 220, f.name, 13, nameCol, true, LEFT, _camModal));

				var sub = f.supported
					? ((f.description != null && f.description.trim().length > 0) ? f.description.trim() : 'Archive ready for auto-install')
					: 'Archive format not supported for auto-install (open link in browser)';
				var subCol = f.supported ? MiuixUI.COL_SUMMARY : MiuixUI.COL_WARN;
				_listGroup.add(MiuixUI.makeText(rx + 14, ry + 28, rowW - 220, sub, 11, subCol, false, LEFT, _camModal));

				var szTxt = GameBananaClient.formatBytes(f.size);
				_listGroup.add(MiuixUI.makeText(rx + rowW - 202, ry + 19, 86, szTxt, 11, nameCol, true, RIGHT, _camModal));

				if (f.supported)
				{
					var capFile = f;
					_listGroup.add(new MiuixButton(
						rx + rowW - 106, ry + 12, 94, 30,
						'Download',
						function() { startDownload(capFile.url, capFile.name); },
						MiuixUI.COL_PRIMARY, MiuixUI.COL_PRIMARY_HOVER, FlxColor.WHITE, 9, 11, _camModal
					));
				}
				else
				{
					_listGroup.add(new MiuixButton(
						rx + rowW - 106, ry + 12, 94, 30,
						'Open Link',
						function() { if (_modUrl.length > 0) CoolUtil.browserLoad(_modUrl); },
						MiuixUI.COL_WARN_BG, MiuixUI.COL_WARN, MiuixUI.COL_WARN, 9, 10, _camModal
					));
				}

				ry += rowH + 8;
			}
		}

		if (page.altSources.length > 0)
		{
			var maxY:Float = _panelY + _panelH - 86;
			if (ry + 30 < maxY)
			{
				ry += 8;
				_listGroup.add(MiuixUI.makeText(rx, ry, rowW, 'ALTERNATE SOURCES', 11, MiuixUI.COL_SUMMARY, true, LEFT, _camModal));
				ry += 22;

				var shownAlt = 0;
				for (a in page.altSources)
				{
					if (shownAlt >= 5) break;
					var altH = 46;
					if (ry + altH > maxY) break;
					shownAlt++;
					var isAltDriveFolder = GameBananaClient.isGoogleDriveFolderUrl(a.url);
					var isAltDriveFile = !isAltDriveFolder && GameBananaClient.isGoogleDriveUrl(a.url);
					var isAltExtBrowser = !isAltDriveFolder && !isAltDriveFile && GameBananaClient.isExternalBrowserMirrorUrl(a.url);
					_listGroup.add(makeFrosted(rx, ry, rowW, altH, 10, rowTint, rimCol));
					var desc = (a.description != null && a.description.trim().length > 0) ? a.description.trim() : 'Alternate Mirror';
					if (isAltDriveFolder || isAltDriveFile || isAltExtBrowser)
					{
						_listGroup.add(MiuixUI.makeText(rx + 14, ry + 7, rowW - 140, desc, 12, MiuixUI.COL_ON_SURFACE, true, LEFT, _camModal));
						var altSub = isAltDriveFolder
							? 'Google Drive folder — browse & download in-app'
							: (isAltDriveFile ? 'Google Drive file — direct download in-app' : (GameBananaClient.getMirrorHostLabel(a.url) + ' (beta) — floating browser, click Download'));
						_listGroup.add(MiuixUI.makeText(rx + 14, ry + 24, rowW - 140, altSub, 10, MiuixUI.COL_SUMMARY, false, LEFT, _camModal));
					}
					else
					{
						_listGroup.add(MiuixUI.makeText(rx + 14, ry + 14, rowW - 140, desc, 12, MiuixUI.COL_ON_SURFACE, true, LEFT, _camModal));
					}
					var capUrl = a.url;
					var capDesc = desc;
					if (isAltDriveFolder)
					{
						_listGroup.add(new MiuixButton(
							rx + rowW - 116, ry + 9, 104, 28,
							'Open Folder',
							function() { loadDriveFolder(capUrl, capDesc, true); },
							MiuixUI.COL_PRIMARY, MiuixUI.COL_PRIMARY_HOVER, FlxColor.WHITE, 8, 10, _camModal
						));
					}
					else if (isAltDriveFile)
					{
						_listGroup.add(new MiuixButton(
							rx + rowW - 116, ry + 9, 104, 28,
							'Download',
							function() { startDriveUrlDownload(capUrl, capDesc); },
							MiuixUI.COL_PRIMARY, MiuixUI.COL_PRIMARY_HOVER, FlxColor.WHITE, 8, 10, _camModal
						));
					}
					else if (isAltExtBrowser)
					{
						_listGroup.add(new MiuixButton(
							rx + rowW - 116, ry + 9, 104, 28,
							'Open (Beta)',
							function() { startMediaFireAssist(capUrl, capDesc, true); },
							MiuixUI.COL_WARN_BG, MiuixUI.COL_WARN, MiuixUI.COL_WARN, 8, 10, _camModal
						));
					}
					else
					{
						_listGroup.add(new MiuixButton(
							rx + rowW - 116, ry + 9, 104, 28,
							'Open Link',
							function() { CoolUtil.browserLoad(capUrl); },
							MiuixUI.isDarkMode ? 0x2CFFFFFF : 0x18000000, MiuixUI.COL_PRIMARY, MiuixUI.COL_ON_SURFACE, 8, 10, _camModal
						));
					}
					ry += altH + 7;
				}
			}
		}
	}

	function loadDriveFolder(folderUrl:String, label:String, pushBack:Bool)
	{
		var clean = GameBananaClient.sanitizeGoogleDriveFolderUrl(folderUrl);
		if (clean.length == 0) return;
		if (pushBack)
			_folderStack.push({url: _openLinkUrl, title: _headerTitleTxt != null ? _headerTitleTxt.text : _modTitle});
		_openLinkUrl = clean;
		if (_navBackBtn != null)
			_navBackBtn.visible = _navBackBtn.active = (_folderStack.length > 0);
		if (_headerTitleTxt != null)
			_headerTitleTxt.text = (label != null && label.trim().length > 0) ? label.trim() : 'Google Drive Folder';
		_listGroup.clear();
		_statusTxt.visible = true;
		_statusTxt.color = MiuixUI.COL_SUMMARY;
		_statusTxt.text = 'Loading Google Drive folder...';

		GameBananaClient.listGoogleDriveFolder(clean, function(title:String, entries:Array<GBDriveFolderEntry>, err:String) {
			if (_closing || _openLinkUrl != clean) return;
			if (err != null || entries == null)
			{
				_statusTxt.text = 'Folder error: ' + (err != null ? err : 'Unknown error');
				_statusTxt.color = MiuixUI.COL_ERROR;
				return;
			}
			if (title != null && title.trim().length > 0 && _headerTitleTxt != null)
				_headerTitleTxt.text = title.trim();
			populateDriveFolder(entries, title);
		});
	}

	function populateDriveFolder(entries:Array<GBDriveFolderEntry>, folderTitle:String)
	{
		_listGroup.clear();
		_statusTxt.visible = false;

		var rx:Float = _panelX + 20;
		var ry:Float = _panelY + 64;
		var rowW:Int = _panelW - 40;
		var maxY:Float = _panelY + _panelH - 84;
		var rowTint = MiuixUI.isDarkMode ? 0xB01D2332 : 0xDDF4F7FB;
		var rimCol = MiuixUI.isDarkMode ? 0x2CFFFFFF : 0x20000000;

		var hdrLabel = (folderTitle != null && folderTitle.trim().length > 0)
			? ('GOOGLE DRIVE FOLDER  -  ' + folderTitle.trim().toUpperCase())
			: 'GOOGLE DRIVE FOLDER';
		_listGroup.add(MiuixUI.makeText(rx, ry, rowW - 148, hdrLabel, 11, MiuixUI.COL_SUMMARY, true, LEFT, _camModal));
		var curFolderUrl = _openLinkUrl;
		var curFolderName = (folderTitle != null && folderTitle.trim().length > 0) ? folderTitle.trim() : _modTitle;
		if (entries.length > 0 && GameBananaClient.isGoogleDriveFolderUrl(curFolderUrl))
		{
			_listGroup.add(new MiuixButton(
				rx + rowW - 138, ry - 6, 138, 24,
				backend.Language.getPhrase('dl_download_folder', 'Download Folder'),
				function() { startDriveFolderDownload(curFolderUrl, curFolderName); },
				MiuixUI.COL_SUCCESS, MiuixUI.COL_PRIMARY_HOVER, FlxColor.WHITE, 8, 10, _camModal
			));
		}
		ry += 24;

		if (entries.length == 0)
		{
			_listGroup.add(MiuixUI.makeText(rx, ry, rowW, 'No files found in this public Google Drive folder.', 12, MiuixUI.COL_SUMMARY, false, LEFT, _camModal));
			return;
		}

		for (entry in entries)
		{
			var rowH = 54;
			if (ry + rowH > maxY) break;
			var okRow = entry.isFolder || entry.supported;
			_listGroup.add(makeFrosted(rx, ry, rowW, rowH, 12, okRow ? rowTint : 0x6612151E, rimCol));

			var nameCol = okRow ? MiuixUI.COL_ON_SURFACE : MiuixUI.COL_SUMMARY;
			var txtW = entry.isFolder ? (rowW - 236) : (rowW - 140);
			_listGroup.add(MiuixUI.makeText(rx + 14, ry + 8, txtW, entry.name, 13, nameCol, true, LEFT, _camModal));

			var sub = entry.isFolder
				? 'Subfolder — open or download recursively'
				: (entry.supported ? backend.Language.getPhrase('dl_drive_ready', 'Google Drive archive ready for auto-install') : backend.Language.getPhrase('dl_drive_item', 'Individual mod file (use Download Folder above)'));
			var subCol = entry.isFolder ? MiuixUI.COL_PRIMARY : (entry.supported ? MiuixUI.COL_SUMMARY : MiuixUI.COL_WARN);
			_listGroup.add(MiuixUI.makeText(rx + 14, ry + 28, txtW, sub, 11, subCol, false, LEFT, _camModal));

			var capEntry = entry;
			if (entry.isFolder)
			{
				_listGroup.add(new MiuixButton(
					rx + rowW - 216, ry + 12, 100, 30,
					'Open',
					function() { loadDriveFolder(capEntry.url, capEntry.name, true); },
					MiuixUI.COL_SECONDARY_BTN, MiuixUI.COL_SECONDARY_BTN_HOVER, MiuixUI.COL_ON_SURFACE, 9, 10, _camModal
				));
				_listGroup.add(new MiuixButton(
					rx + rowW - 108, ry + 12, 96, 30,
					'Download',
					function() { startDriveFolderDownload(capEntry.url, capEntry.name); },
					MiuixUI.COL_PRIMARY, MiuixUI.COL_PRIMARY_HOVER, FlxColor.WHITE, 9, 10, _camModal
				));
			}
			else if (entry.supported)
			{
				_listGroup.add(new MiuixButton(
					rx + rowW - 116, ry + 12, 104, 30,
					'Download',
					function() { startDriveUrlDownload(capEntry.url, capEntry.name, capEntry.name); },
					MiuixUI.COL_PRIMARY, MiuixUI.COL_PRIMARY_HOVER, FlxColor.WHITE, 9, 11, _camModal
				));
			}
			else
			{
				_listGroup.add(new MiuixButton(
					rx + rowW - 116, ry + 12, 104, 30,
					'Open Link',
					function() { CoolUtil.browserLoad(capEntry.url); },
					MiuixUI.COL_WARN_BG, MiuixUI.COL_WARN, MiuixUI.COL_WARN, 9, 10, _camModal
				));
			}
			ry += rowH + 8;
		}
	}

	function startMediaFireAssist(mfUrl:String, label:String, pushBack:Bool)
	{
		var clean = GameBananaClient.sanitizeExternalMirrorUrl(mfUrl);
		if (clean.length == 0) return;
		var hostLabel = GameBananaClient.getMirrorHostLabel(clean);
		#if (sys && (!mobile || android))
		if (_mfSessionDir.length > 0 && !_mfImported)
		{
			GameBananaClient.cleanupMirrorSession(_mfSessionDir);
			_mfSessionDir = '';
		}
		#end
		if (pushBack)
			_folderStack.push({url: _openLinkUrl, title: _headerTitleTxt != null ? _headerTitleTxt.text : _modTitle});
		_mfActive = true;
		_mfUrl = clean;
		_mfTitle = (label != null && label.trim().length > 0) ? label.trim() : (hostLabel + ' (Beta)');
		_openLinkUrl = clean;
		_mfImported = false;
		_mfCandidatePath = '';
		_mfCandidateSize = -1;
		_mfCandidateStable = 0;
		_mfPartialSize = -1;
		_mfPartialStamp = 0;
		_mfPollTimer = 0;
		_mfWatchDir = '';

		if (_navBackBtn != null)
			_navBackBtn.visible = _navBackBtn.active = (_folderStack.length > 0);
		if (_headerTitleTxt != null)
			_headerTitleTxt.text = _mfTitle;

		var launchRes = GameBananaClient.createIsolatedMirrorSession(clean);
		_mfSessionDir = launchRes.sessionDir;
		_mfWatchDir = launchRes.downloadDir;

		_listGroup.clear();
		_statusTxt.visible = false;
		var rx:Float = _panelX + 20;
		var ry:Float = _panelY + 66;
		var rowW:Int = _panelW - 40;
		var rowTint = MiuixUI.isDarkMode ? 0xB01D2332 : 0xDDF4F7FB;
		var rimCol = MiuixUI.isDarkMode ? 0x2CFFFFFF : 0x20000000;

		_listGroup.add(MiuixUI.makeText(rx, ry, rowW, hostLabel.toUpperCase() + '  ·  ' + backend.Language.getPhrase('dl_isolated_tag', 'ISOLATED IMPORT (BETA)'), 11, MiuixUI.COL_WARN, true, LEFT, _camModal));
		ry += 24;
		_listGroup.add(makeFrosted(rx, ry, rowW, 134, 14, rowTint, rimCol));
		_listGroup.add(MiuixUI.makeText(rx + 18, ry + 14, rowW - 36, backend.Language.getPhrase('dl_click_dl', 'Click Download in the browser window'), 15, MiuixUI.COL_ON_SURFACE, true, LEFT, _camModal));
		var subMsg = #if (sys && !mobile)
			(launchRes.ok
				? backend.Language.getPhrase('dl_isolated_pc', 'Isolated window opened. Downloads go to a private temp folder (never ~/Downloads) and auto-clean after import.')
				: ('Could not open isolated browser: ' + launchRes.error))
			#elseif android
			(launchRes.ok
				? backend.Language.getPhrase('dl_isolated_android', 'In-app browser opened. Tap Download and the file imports directly into Uli Engine (auto-cleans temp data).')
				: ('Could not open in-app browser: ' + launchRes.error))
			#else
			backend.Language.getPhrase('dl_isolated_other', 'Browser opened. Isolated download watching is desktop-only.')
			#end;
		_listGroup.add(MiuixUI.makeText(rx + 18, ry + 42, rowW - 36, subMsg, 11, MiuixUI.COL_SUMMARY, false, LEFT, _camModal));
		_mfInfoTxt = MiuixUI.makeText(rx + 18, ry + 94, rowW - 36,
			#if (sys && (!mobile || android)) (launchRes.ok ? backend.Language.getPhrase('dl_waiting', 'Waiting for download...') : backend.Language.getPhrase('dl_unavailable', 'Unavailable on this device.')) #else backend.Language.getPhrase('dl_waiting_short', 'Waiting...') #end,
			12, launchRes.ok ? MiuixUI.COL_PRIMARY : MiuixUI.COL_ERROR, true, LEFT, _camModal);
		_listGroup.add(_mfInfoTxt);

		var by = ry + 150;
		if (launchRes.ok)
		{
			_listGroup.add(new MiuixButton(
				rx, by, 156, 36,
				backend.Language.getPhrase('dl_open_browser', 'Open Browser'),
				function() {
					var re = GameBananaClient.reopenIsolatedMirrorBrowser(_mfUrl, _mfSessionDir);
					if (!re.ok && _mfInfoTxt != null) { _mfInfoTxt.text = re.error; _mfInfoTxt.color = MiuixUI.COL_ERROR; }
				},
				MiuixUI.COL_PRIMARY, MiuixUI.COL_PRIMARY_HOVER, FlxColor.WHITE, 10, 11, _camModal
			));
		}
	}

	function beginMediaFireImport(filePath:String)
	{
		if (_mfImported || _closing) return;
		_mfImported = true;
		_failNotified = false;
		var gbOverride = (_modId > 0) ? GameBananaClient.sanitizeModPageUrl(_modUrl) : '';
		var directExtSave = false;
		var sourceMirrorUrl = (gbOverride.length > 0) ? gbOverride : GameBananaClient.sanitizeMirrorUrl(_mfUrl);
		if (gbOverride.length == 0 && _capturedExternalUrl.length > 0)
		{
			sourceMirrorUrl = _capturedExternalUrl;
			directExtSave = true;
		}
		else if (gbOverride.length == 0 && sourceMirrorUrl.length == 0 && _saveUrlContains.length > 0 && _mfUrl.toLowerCase().indexOf(_saveUrlContains.toLowerCase()) >= 0)
		{
			sourceMirrorUrl = _mfUrl;
			directExtSave = true;
		}
		var useTitle = (gbOverride.length > 0) ? _modTitle : haxe.io.Path.withoutDirectory(filePath);
		var sessionToClean = _mfSessionDir;
		_mfSessionDir = '';
		if (_mfInfoTxt != null)
		{
			_mfInfoTxt.text = backend.Language.getPhrase('dl_complete_installing', 'Download complete — installing {1}...', [haxe.io.Path.withoutDirectory(filePath)]);
			_mfInfoTxt.color = MiuixUI.COL_SUCCESS;
		}
		_activeTask = GameBananaClient.startLocalArchiveImport(filePath, useTitle, sourceMirrorUrl, _onInstalled, function(err:String) {
			notifyFailure(err);
		}, sessionToClean, _saveHostUrl, _saveUrlContains, directExtSave);
		_progressGroup.visible = true;
		_progressBar.progress = _activeTask.progress;
		_progressTxt.text = _activeTask.phase;
		_progressTxt.color = MiuixUI.COL_ON_SURFACE;
	}

	function pollMediaFireDownloads(elapsed:Float)
	{
		#if android
		if (!_mfActive || _mfImported || _mfWatchDir.length == 0) return;
		_mfPollTimer -= elapsed;
		if (_mfPollTimer > 0) return;
		_mfPollTimer = 0.25;
		var st:Dynamic = GameBananaClient.pollAndroidMirrorStatus();
		var state:String = (st != null && st.state != null) ? Std.string(st.state) : 'idle';
		if (state == 'downloading')
		{
			var fName:String = (st.file != null) ? Std.string(st.file) : 'archive';
			var gotB:Float = (st.got != null) ? Std.parseFloat(Std.string(st.got)) : 0;
			var totB:Float = (st.total != null) ? Std.parseFloat(Std.string(st.total)) : 0;
			if (Math.isNaN(gotB) || gotB < 0) gotB = 0;
			if (Math.isNaN(totB) || totB < 0) totB = 0;
			var nowStamp = haxe.Timer.stamp();
			var speedBps:Float = 0;
			if (_mfPartialSize >= 0 && _mfPartialStamp > 0 && nowStamp > _mfPartialStamp && gotB >= _mfPartialSize)
				speedBps = (gotB - _mfPartialSize) / (nowStamp - _mfPartialStamp);
			_mfPartialSize = gotB;
			_mfPartialStamp = nowStamp;
			if (_mfInfoTxt != null)
			{
				_mfInfoTxt.text = backend.Language.getPhrase('dl_downloading_direct', 'Downloading {1} directly into Uli Engine...', [fName]);
				_mfInfoTxt.color = MiuixUI.COL_PRIMARY;
			}
			if (_activeTask == null && _progressGroup != null)
			{
				_progressGroup.visible = true;
				_progressBar.progress = (totB > 0)
					? Math.min(0.98, gotB / totB)
					: Math.min(0.95, 0.08 + (gotB / (gotB + 16 * 1024 * 1024)) * 0.87);
				var statTxt = (totB > 0)
					? '${Math.round(Math.min(100, (gotB / totB) * 100))}%  ·  ${GameBananaClient.formatBytes(gotB)} / ${GameBananaClient.formatBytes(totB)}'
					: backend.Language.getPhrase('dl_downloading_bytes', 'Downloading  ·  {1}', [GameBananaClient.formatBytes(gotB)]);
				if (speedBps > 1024)
					statTxt += '  ·  ${GameBananaClient.formatBytes(speedBps)}/s';
				_progressTxt.text = statTxt;
				_progressTxt.color = MiuixUI.COL_ON_SURFACE;
			}
		}
		else if (state == 'done' && st.path != null)
		{
			if (_saveHostUrl.length > 0)
			{
				var targetHost = GameBananaClient.getUrlHost(_saveHostUrl);
				var filt = _saveUrlContains.toLowerCase();
				var cands = [
					st.sourceUrl != null ? Std.string(st.sourceUrl) : '',
					st.downloadUrl != null ? Std.string(st.downloadUrl) : ''
				];
				for (rawCand in cands)
				{
					var cleanCand = GameBananaClient.sanitizeExternalMirrorUrl(rawCand);
					if (cleanCand.length == 0 || GameBananaClient.getUrlHost(cleanCand) != targetHost) continue;
					if (filt.length == 0 || cleanCand.toLowerCase().indexOf(filt) >= 0)
					{
						_capturedExternalUrl = cleanCand;
						break;
					}
				}
			}
			var dlPath = Std.string(st.path);
			if (dlPath.length > 0 && sys.FileSystem.exists(dlPath))
				beginMediaFireImport(dlPath);
		}
		else if (state == 'error')
		{
			var errMsg:String = (st.msg != null) ? Std.string(st.msg) : 'Download failed';
			if (_mfInfoTxt != null)
			{
				_mfInfoTxt.text = errMsg;
				_mfInfoTxt.color = MiuixUI.COL_ERROR;
			}
		}
		else if (state == 'closed')
		{
			if (_mfInfoTxt != null)
			{
				_mfInfoTxt.text = backend.Language.getPhrase('dl_browser_closed', 'Browser closed. Tap Open Browser to retry.');
				_mfInfoTxt.color = MiuixUI.COL_SUMMARY;
			}
		}
		return;
		#elseif (sys && !mobile)
		if (!_mfActive || _mfImported || _mfWatchDir.length == 0) return;
		_mfPollTimer -= elapsed;
		if (_mfPollTimer > 0) return;
		_mfPollTimer = 0.35;

		var activePartial = '';
		var activePartialSize:Float = 0;
		var bestPath = '';
		var bestName = '';
		var bestSize:Float = 0;
		var bestMtime:Float = 0;

		try
		{
			for (name in sys.FileSystem.readDirectory(_mfWatchDir))
			{
				var low = name.toLowerCase();
				if (low.endsWith('.crdownload') || low.endsWith('.part') || low.endsWith('.tmp') || low.endsWith('.opdownload') || low.endsWith('.download'))
				{
					activePartial = name;
					try
					{
						var pf = haxe.io.Path.join([_mfWatchDir, name]);
						if (!sys.FileSystem.isDirectory(pf))
							activePartialSize = sys.FileSystem.stat(pf).size;
					}
					catch (_:Dynamic) {}
					continue;
				}
				var full = haxe.io.Path.join([_mfWatchDir, name]);
				try
				{
					if (sys.FileSystem.isDirectory(full)) continue;
					if (!GameBananaClient.isArchiveSupported(name))
					{
						try sys.FileSystem.deleteFile(full) catch (_:Dynamic) {}
						if (_mfInfoTxt != null)
						{
							_mfInfoTxt.text = backend.Language.getPhrase('dl_blocked_file', 'Blocked unsupported file: {1} (only mod archives allowed).', [name]);
							_mfInfoTxt.color = MiuixUI.COL_ERROR;
						}
						continue;
					}
					var st = sys.FileSystem.stat(full);
					var mtime = st.mtime.getTime() / 1000.0;
					var sz:Float = st.size;
					if (sz < 1024) continue;
					if (mtime >= bestMtime)
					{
						bestMtime = mtime;
						bestPath = full;
						bestName = name;
						bestSize = sz;
					}
				}
				catch (_:Dynamic) {}
			}
		}
		catch (_:Dynamic) {}

		if (bestPath.length > 0 && activePartial.length == 0)
		{
			if (_mfCandidatePath == bestPath && Math.abs(_mfCandidateSize - bestSize) < 0.5)
			{
				_mfCandidateStable++;
				if (_mfInfoTxt != null)
				{
					_mfInfoTxt.text = backend.Language.getPhrase('dl_installing', 'Installing {1} ({2})...', [bestName, GameBananaClient.formatBytes(bestSize)]);
					_mfInfoTxt.color = MiuixUI.COL_PRIMARY;
				}
				if (_mfCandidateStable >= 1)
					beginMediaFireImport(bestPath);
			}
			else
			{
				_mfCandidatePath = bestPath;
				_mfCandidateSize = bestSize;
				_mfCandidateStable = 0;
				if (_mfInfoTxt != null)
				{
					_mfInfoTxt.text = backend.Language.getPhrase('dl_finishing', 'Finishing {1} ({2})...', [bestName, GameBananaClient.formatBytes(bestSize)]);
					_mfInfoTxt.color = MiuixUI.COL_PRIMARY;
				}
			}
		}
		else if (activePartial.length > 0)
		{
			_mfCandidateStable = 0;
			var nowStamp = haxe.Timer.stamp();
			var speedBps:Float = 0;
			if (_mfPartialSize >= 0 && _mfPartialStamp > 0 && nowStamp > _mfPartialStamp && activePartialSize >= _mfPartialSize)
				speedBps = (activePartialSize - _mfPartialSize) / (nowStamp - _mfPartialStamp);
			_mfPartialSize = activePartialSize;
			_mfPartialStamp = nowStamp;

			var cleanPart = activePartial;
			for (ext in ['.crdownload', '.part', '.tmp', '.opdownload', '.download'])
				if (cleanPart.toLowerCase().endsWith(ext))
					cleanPart = cleanPart.substr(0, cleanPart.length - ext.length);
			var statTxt = backend.Language.getPhrase('dl_downloading_bytes', 'Downloading  ·  {1}', [GameBananaClient.formatBytes(activePartialSize)]);
			if (speedBps > 1024)
				statTxt += '  ·  ${GameBananaClient.formatBytes(speedBps)}/s';
			if (_mfInfoTxt != null)
			{
				_mfInfoTxt.text = backend.Language.getPhrase('dl_downloading_auto_close', 'Downloading {1}... (browser closes automatically when done)', [cleanPart]);
				_mfInfoTxt.color = MiuixUI.COL_PRIMARY;
			}
			if (_activeTask == null && _progressGroup != null)
			{
				_progressGroup.visible = true;
				_progressBar.progress = Math.min(0.95, 0.08 + (activePartialSize / (activePartialSize + 16 * 1024 * 1024)) * 0.87);
				_progressTxt.text = statTxt;
				_progressTxt.color = MiuixUI.COL_ON_SURFACE;
			}
		}
		#end
	}

	function navigateBack()
	{
		_mfActive = false;
		#if (sys && (!mobile || android))
		if (_mfSessionDir.length > 0 && !_mfImported)
		{
			GameBananaClient.cleanupMirrorSession(_mfSessionDir);
			_mfSessionDir = '';
		}
		#end
		if (_folderStack.length == 0)
		{
			closeModal();
			return;
		}
		var prev = _folderStack.pop();
		if (_navBackBtn != null)
			_navBackBtn.visible = _navBackBtn.active = (_folderStack.length > 0);
		if (prev != null && GameBananaClient.isGoogleDriveFolderUrl(prev.url))
		{
			loadDriveFolder(prev.url, prev.title, false);
		}
		else if (_loadedPage != null)
		{
			_openLinkUrl = _modUrl;
			if (_headerTitleTxt != null) _headerTitleTxt.text = _modTitle;
			populateFiles(_loadedPage);
		}
	}

	function startDriveFolderDownload(folderUrl:String, label:String)
	{
		if (_closing) return;
		_failNotified = false;
		var gbOverride = (_modId > 0) ? GameBananaClient.sanitizeModPageUrl(_modUrl) : '';
		_activeTask = GameBananaClient.startGoogleDriveFolderDownload(
			folderUrl,
			label,
			_onInstalled,
			function(err:String) { notifyFailure(err); },
			gbOverride
		);
		_progressGroup.visible = true;
		_progressBar.progress = _activeTask.progress;
		_progressTxt.text = _activeTask.phase;
		_progressTxt.color = MiuixUI.COL_ON_SURFACE;
	}

	function startDriveUrlDownload(driveUrl:String, label:String, ?fileNameHint:String = '')
	{
		if (_closing) return;
		_failNotified = false;
		var gbOverride = (_modId > 0) ? GameBananaClient.sanitizeModPageUrl(_modUrl) : '';
		var useTitle = (gbOverride.length > 0) ? _modTitle : label;
		_activeTask = GameBananaClient.startGoogleDriveDownload(
			driveUrl,
			useTitle,
			_onInstalled,
			function(err:String) { notifyFailure(err); },
			fileNameHint,
			gbOverride
		);
		_progressGroup.visible = true;
		_progressBar.progress = _activeTask.progress;
		_progressTxt.text = _activeTask.phase;
		_progressTxt.color = MiuixUI.COL_ON_SURFACE;
	}

	function startDriveDownload()
	{
		if (_closing) return;
		_failNotified = false;
		_activeTask = GameBananaClient.startGoogleDriveDownload(_modUrl, _modTitle, _onInstalled, function(err:String) {
			notifyFailure(err);
		});
		_progressGroup.visible = true;
		_progressBar.progress = _activeTask.progress;
		_progressTxt.text = _activeTask.phase;
		_progressTxt.color = MiuixUI.COL_ON_SURFACE;
	}

	function startDownload(url:String, fileName:String)
	{
		if (_closing) return;
		_failNotified = false;
		_activeTask = GameBananaClient.startBackgroundDownload(url, fileName, _modTitle, _modUrl, _onInstalled, function(err:String) {
			notifyFailure(err);
		});
		_progressGroup.visible = true;
		_progressBar.progress = _activeTask.progress;
		_progressTxt.text = _activeTask.phase;
		_progressTxt.color = MiuixUI.COL_ON_SURFACE;
	}

	function closeModal()
	{
		if (_closing) return;
		// Keep _activeTask alive in background so downloads finish seamlessly
		_closing = true;
		FlxG.sound.play(Paths.sound('cancelMenu'), 0.45);
		Controls.suppressBack(0.2);
		close();
	}

	override function update(elapsed:Float)
	{
		super.update(elapsed);
		GameBananaClient.pollMainCallbacks();
		ModImporter.pollMainThreadCallbacks();
		if (_closing) return;
		pollMediaFireDownloads(elapsed);

		if (_activeTask != null)
		{
			_progressGroup.visible = true;
			if (!_activeTask.done && _activeTask.phase == 'Downloading...')
			{
				_progressBar.progress = _activeTask.progress;
				var txt = _activeTask.total > 0
					? '${Math.round(_activeTask.progress * 100)}%  ·  ${GameBananaClient.formatBytes(_activeTask.got)} / ${GameBananaClient.formatBytes(_activeTask.total)}'
					: GameBananaClient.formatBytes(_activeTask.got);
				if (_activeTask.speedBps > 1024)
					txt += '  ·  ${GameBananaClient.formatBytes(_activeTask.speedBps)}/s';
				var eta = GameBananaClient.formatEta(_activeTask.etaSec);
				if (eta.length > 0) txt += '  ·  $eta';
				_progressTxt.text = txt;
				_progressTxt.color = MiuixUI.COL_ON_SURFACE;
			}
			else
			{
				_progressBar.progress = _activeTask.done ? 1.0 : _activeTask.progress;
				_progressTxt.text = _activeTask.phase;
				if (_activeTask.done)
					_progressTxt.color = _activeTask.ok ? MiuixUI.COL_SUCCESS : MiuixUI.COL_ERROR;
				else
					_progressTxt.color = MiuixUI.COL_ON_SURFACE;
			}
		}

		if (controls.BACK #if android || FlxG.android.justReleased.BACK #end)
		{
			if (_folderStack.length > 0) navigateBack();
			else closeModal();
		}
	}

	override function destroy()
	{
		#if (sys && (!mobile || android))
		if (_mfSessionDir.length > 0 && !_mfImported)
		{
			GameBananaClient.cleanupMirrorSession(_mfSessionDir);
			_mfSessionDir = '';
		}
		#end
		var cam = _camModal;
		_camModal = null;
		super.destroy();
		if (cam != null)
		{
			if (FlxG.cameras.list.contains(cam))
				FlxG.cameras.remove(cam, true);
			else
				cam.destroy();
		}
	}
}
