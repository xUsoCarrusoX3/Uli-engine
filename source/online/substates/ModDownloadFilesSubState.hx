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
import online.OnlineUiKit;
import online.mods.GameBananaClient;
import online.mods.GameBananaClient.GBDownloadPage;
import online.mods.GameBananaClient.GBDownloadTask;

using StringTools;

class ModDownloadFilesSubState extends MusicBeatSubstate
{
	var _modId:Int;
	var _modTitle:String;
	var _modUrl:String;
	var _onInstalled:String->Void;

	var _camModal:FlxCamera;
	var _listGroup:FlxGroup;
	var _statusTxt:FlxText;
	var _progressGroup:FlxGroup;
	var _progressBar:MiuixProgressBar;
	var _progressTxt:FlxText;
	var _bgBtn:MiuixButton;
	var _cancelBtn:MiuixButton;
	var _openGbBtn:MiuixButton;
	var _closeBtn:MiuixButton;

	var _activeTask:GBDownloadTask = null;
	var _closing:Bool = false;
	var _panelX:Float = 0;
	var _panelY:Float = 0;
	var _panelW:Int = 760;
	var _panelH:Int = 520;

	public function new(modId:Int, modTitle:String, modUrl:String, ?onInstalled:String->Void)
	{
		super();
		_modId = modId;
		_modTitle = (modTitle != null && modTitle.trim().length > 0) ? modTitle.trim() : ('GameBanana Mod #$modId');
		_modUrl = GameBananaClient.sanitizeModPageUrl(modUrl);
		if (_modUrl.length == 0 && modId > 0)
			_modUrl = GameBananaClient.MOD_URL_PREFIX + modId;
		_onInstalled = onInstalled;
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
		backdrop.alpha = MiuixUI.isDarkMode ? 0.72 : 0.45;
		backdrop.scrollFactor.set();
		backdrop.cameras = [_camModal];
		add(backdrop);

		_panelX = Math.floor((FlxG.width - _panelW) * 0.5);
		_panelY = Math.floor((FlxG.height - _panelH) * 0.5);

		add(OnlineUiKit.makeGlassPanel(_panelX, _panelY, _panelW, _panelH, MiuixUI.COL_CARD, 14, MiuixUI.COL_OUTLINE, 1.2, false, _camModal));

		// Header bar (compact PsychUI x MIUIX)
		add(OnlineUiKit.makeGlassPanel(_panelX + 1, _panelY + 1, _panelW - 2, 46, MiuixUI.COL_CARD_HIGH, 13, 0, 0, false, _camModal));
		var hdrLine = new FlxSprite(_panelX, _panelY + 46).makeGraphic(_panelW, 1, MiuixUI.COL_DIVIDER);
		hdrLine.scrollFactor.set();
		hdrLine.cameras = [_camModal];
		add(hdrLine);

		add(MiuixUI.makeText(_panelX + 20, _panelY + 13, _panelW - 210, _modTitle, 16, MiuixUI.COL_ON_SURFACE, true, LEFT, _camModal));

		_openGbBtn = new MiuixButton(
			_panelX + _panelW - 156, _panelY + 9, 108, 28,
			'Open GB',
			function() { if (_modUrl.length > 0) CoolUtil.browserLoad(_modUrl); },
			MiuixUI.COL_SECONDARY_BTN, MiuixUI.COL_SECONDARY_BTN_HOVER, MiuixUI.COL_ON_SECONDARY_BTN, 6, 11, _camModal
		);
		add(_openGbBtn);

		_closeBtn = new MiuixButton(
			_panelX + _panelW - 40, _panelY + 9, 28, 28,
			'X',
			function() { closeModal(); },
			MiuixUI.COL_SECONDARY_BTN, MiuixUI.COL_SECONDARY_BTN_HOVER, MiuixUI.COL_ON_SECONDARY_BTN, 6, 12, _camModal
		);
		add(_closeBtn);

		_statusTxt = MiuixUI.makeText(_panelX + 24, _panelY + 62, _panelW - 48, 'Loading files from GameBanana...', 13, MiuixUI.COL_SUMMARY, false, LEFT, _camModal);
		add(_statusTxt);

		_listGroup = new FlxGroup();
		add(_listGroup);

		// Bottom download progress bar (continues in background when modal is closed!)
		_progressGroup = new FlxGroup();
		add(_progressGroup);
		_progressGroup.add(OnlineUiKit.makeGlassPanel(_panelX + 18, _panelY + _panelH - 72, _panelW - 36, 56, MiuixUI.COL_CARD_HIGH, 10, MiuixUI.COL_DIVIDER, 1.0, false, _camModal));
		_progressTxt = MiuixUI.makeText(_panelX + 32, _panelY + _panelH - 64, _panelW - 266, '', 12, MiuixUI.COL_ON_SURFACE, true, LEFT, _camModal);
		_progressGroup.add(_progressTxt);
		_progressBar = new MiuixProgressBar(_panelX + 32, _panelY + _panelH - 36, _panelW - 266, 10, MiuixUI.COL_PRIMARY, _camModal);
		_progressGroup.add(_progressBar);

		_bgBtn = new MiuixButton(
			_panelX + _panelW - 224, _panelY + _panelH - 58, 102, 30,
			'Background',
			function() { closeModal(); },
			MiuixUI.COL_SECONDARY_BTN, MiuixUI.COL_SECONDARY_BTN_HOVER, MiuixUI.COL_ON_SECONDARY_BTN, 6, 10, _camModal
		);
		_progressGroup.add(_bgBtn);

		_cancelBtn = new MiuixButton(
			_panelX + _panelW - 114, _panelY + _panelH - 58, 82, 30,
			'Cancel',
			function() {
				if (_activeTask != null && !_activeTask.done)
					_activeTask.cancel();
				else
					closeModal();
			},
			MiuixUI.COL_ERROR_BG, MiuixUI.COL_ERROR, MiuixUI.COL_ERROR_TXT, 6, 11, _camModal
		);
		_progressGroup.add(_cancelBtn);
		_progressGroup.visible = false;

		// Re-attach if this mod already has a download running in background
		var existing = GameBananaClient.findTaskByModUrl(_modUrl);
		if (existing != null)
		{
			_activeTask = existing;
			_progressGroup.visible = true;
		}

		GameBananaClient.getModDownloads(_modId, function(page:GBDownloadPage, err:String) {
			if (_closing) return;
			if (err != null || page == null)
			{
				_statusTxt.text = 'Failed to fetch files: ' + (err != null ? err : 'Unknown error');
				_statusTxt.color = MiuixUI.COL_ERROR;
				return;
			}
			if (page.trashed || page.withheld)
			{
				_statusTxt.text = 'This mod is trashed or withheld on GameBanana.';
				_statusTxt.color = MiuixUI.COL_ERROR;
				return;
			}
			populateFiles(page);
		});
	}

	function populateFiles(page:GBDownloadPage)
	{
		_listGroup.clear();
		_statusTxt.visible = false;

		var ry:Float = _panelY + 60;
		var rowW:Int = _panelW - 40;
		var rx:Float = _panelX + 20;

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
				_listGroup.add(OnlineUiKit.makeGlassPanel(
					rx, ry, rowW, rowH,
					f.supported ? MiuixUI.COL_CARD_HIGH : MiuixUI.COL_SURFACE,
					8,
					f.supported ? MiuixUI.COL_DIVIDER : MiuixUI.COL_OUTLINE,
					1.0, false, _camModal
				));

				var nameCol = f.supported ? MiuixUI.COL_ON_SURFACE : MiuixUI.COL_SUMMARY;
				_listGroup.add(MiuixUI.makeText(rx + 14, ry + 8, rowW - 220, f.name, 13, nameCol, true, LEFT, _camModal));

				var sub = f.supported
					? ((f.description != null && f.description.trim().length > 0) ? f.description.trim() : 'Archive ready for auto-install')
					: '.7z is not supported for auto-install (download from browser)';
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
						MiuixUI.COL_PRIMARY, MiuixUI.COL_PRIMARY_HOVER, FlxColor.WHITE, 6, 11, _camModal
					));
				}
				else
				{
					_listGroup.add(new MiuixButton(
						rx + rowW - 106, ry + 12, 94, 30,
						'Open GB',
						function() { if (_modUrl.length > 0) CoolUtil.browserLoad(_modUrl); },
						MiuixUI.COL_WARN_BG, MiuixUI.COL_WARN, MiuixUI.COL_WARN, 6, 10, _camModal
					));
				}

				ry += rowH + 8;
			}
		}

		if (page.altSources.length > 0)
		{
			ry += 8;
			_listGroup.add(MiuixUI.makeText(rx, ry, rowW, 'ALTERNATE FILE SOURCES', 11, MiuixUI.COL_SUMMARY, true, LEFT, _camModal));
			ry += 22;

			var shownAlt = 0;
			for (a in page.altSources)
			{
				if (shownAlt >= 3) break;
				shownAlt++;
				var altH = 44;
				_listGroup.add(OnlineUiKit.makeGlassPanel(rx, ry, rowW, altH, MiuixUI.COL_CARD_HIGH, 8, MiuixUI.COL_DIVIDER, 1.0, false, _camModal));
				_listGroup.add(MiuixUI.makeText(rx + 14, ry + 13, rowW - 135, a.description, 12, MiuixUI.COL_ON_SURFACE, true, LEFT, _camModal));
				var capUrl = a.url;
				_listGroup.add(new MiuixButton(
					rx + rowW - 106, ry + 8, 94, 28,
					'Open Link',
					function() { CoolUtil.browserLoad(capUrl); },
					MiuixUI.COL_SECONDARY_BTN, MiuixUI.COL_SECONDARY_BTN_HOVER, MiuixUI.COL_ON_SECONDARY_BTN, 6, 10, _camModal
				));
				ry += altH + 7;
			}
		}
	}

	function startDownload(url:String, fileName:String)
	{
		if (_closing) return;
		_activeTask = GameBananaClient.startBackgroundDownload(url, fileName, _modTitle, _modUrl, _onInstalled);
		_progressGroup.visible = true;
		_progressBar.progress = _activeTask.progress;
		_progressTxt.text = _activeTask.phase;
		_progressTxt.color = MiuixUI.COL_ON_SURFACE;
	}

	function closeModal()
	{
		if (_closing) return;
		// Intentionally do NOT cancel _activeTask so downloads continue seamlessly in the background!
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
			closeModal();
	}

	override function destroy()
	{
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
