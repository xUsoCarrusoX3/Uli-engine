package states;

import backend.ClientPrefs;
import backend.MusicBeatState;
import backend.ui.MiuixUI;
import backend.ui.MiuixUI.MiuixButton;
import flixel.FlxG;
import flixel.FlxSprite;
import flixel.addons.transition.FlxTransitionableState;
import flixel.text.FlxText;
import online.OnlineUiKit;

using StringTools;

class AndroidAssetsExtractState extends MusicBeatState
{
	public static var checkedThisSession:Bool = false;

	static inline final PANEL_W:Int = 760;
	static inline final PANEL_H:Int = 390;

	var _es:Bool = false;
	var _barFill:FlxSprite;
	var _barW:Int = 660;
	var _barH:Int = 16;
	var _statusTxt:FlxText;
	var _detailTxt:FlxText;
	var _pctTxt:FlxText;
	var _actionBtn:MiuixButton;
	var _started:Bool = false;
	var _finished:Bool = false;
	var _hadError:Bool = false;
	var _displayFrac:Float = 0.0;
	var _pollAccum:Float = 0.0;
	var _doneDelay:Float = 0.0;

	override function create()
	{
		super.create();
		checkedThisSession = true;
		FlxG.mouse.visible = true;

		#if mobile
		if (touchPad != null)
			touchPad.setActionButtonsVisible(false, false);
		#end

		var lang:String = (ClientPrefs.data != null && ClientPrefs.data.language != null)
			? ClientPrefs.data.language.toLowerCase()
			: 'en-us';
		_es = lang.startsWith('es');

		var bg = new FlxSprite(0, 0).makeGraphic(FlxG.width, FlxG.height, OnlineUiKit.BG_CANVAS);
		bg.scrollFactor.set(0, 0);
		add(bg);

		var px = Math.floor((FlxG.width - PANEL_W) * 0.5);
		var py = Math.floor((FlxG.height - PANEL_H) * 0.5);

		add(OnlineUiKit.makeGlassPanel(px, py, PANEL_W, PANEL_H, OnlineUiKit.BG_PANEL_SOLID, 24, OnlineUiKit.BORDER_SUBTLE, 1.0, false));

		var titleStr = _es ? 'Preparando archivos del juego' : 'Preparing Game Assets';
		add(MiuixUI.makeText(px + 28, py + 22, PANEL_W - 56, titleStr, 22, OnlineUiKit.TXT_PRIMARY, true, LEFT));

		add(OnlineUiKit.makeDivider(px + 24, py + 64, PANEL_W - 48, OnlineUiKit.BORDER_SUBTLE));

		var noticeStr = _es
			? 'Copiando los archivos de /assets a /sdcard/.UliEngine/assets para que puedas modificarlos igual que en PC.\nTus cambios siempre se conservan; si borras la carpeta se volveran a copiar automaticamente.'
			: 'Copying game files from /assets to /sdcard/.UliEngine/assets so you can edit them just like on PC.\nYour edits are always preserved; delete the folder anytime to restore defaults automatically.';
		add(MiuixUI.makeText(px + 28, py + 82, PANEL_W - 56, noticeStr, 14, OnlineUiKit.TXT_SECONDARY, false, LEFT));

		var barX:Int = px + 50;
		var barY:Int = py + 196;
		_barW = PANEL_W - 100;

		var barTrack = MiuixUI.makeRoundedSprite(barX, barY, _barW, _barH, OnlineUiKit.BG_INSET, 8, 0, 0);
		add(barTrack);

		_barFill = new FlxSprite(barX, barY).makeGraphic(1, _barH, OnlineUiKit.ACCENT_BLUE);
		_barFill.origin.set(0, 0);
		_barFill.scale.x = 1;
		add(_barFill);

		_pctTxt = MiuixUI.makeText(barX, barY - 28, _barW, '0%', 15, OnlineUiKit.ACCENT_BLUE_TXT, true, RIGHT);
		add(_pctTxt);

		_statusTxt = MiuixUI.makeText(barX, barY - 28, _barW - 80, _es ? 'Escaneando archivos...' : 'Scanning files...', 14, OnlineUiKit.TXT_PRIMARY, true, LEFT);
		add(_statusTxt);

		_detailTxt = MiuixUI.makeText(barX, barY + 28, _barW, '', 12, OnlineUiKit.TXT_MUTED, false, LEFT);
		add(_detailTxt);

		var btnW = 160;
		var btnH = 42;
		_actionBtn = OnlineUiKit.styleMiuixSecondary(
			new MiuixButton(px + PANEL_W - btnW - 28, py + PANEL_H - btnH - 24, btnW, btnH,
				_es ? 'Omitir' : 'Skip', onActionClicked,
				OnlineUiKit.BTN_SECONDARY, OnlineUiKit.BTN_SECONDARY_HOVER, OnlineUiKit.BTN_SECONDARY_TXT, 14, 14),
			14
		);
		add(_actionBtn);

		#if android
		_started = mobile.StorageUtil.startExternalAssetsExtract();
		if (!_started)
		{
			showError(_es ? 'No se pudo iniciar la copia. Se usaran los archivos internos.' : 'Could not start copy. Built-in APK assets will be used.');
		}
		#else
		proceedToTitle();
		#end
	}

	function onActionClicked()
	{
		#if android
		if (!_finished && !_hadError)
			mobile.StorageUtil.cancelExternalAssetsExtract();
		#end
		proceedToTitle();
	}

	function showError(msg:String)
	{
		_hadError = true;
		_finished = true;
		if (_statusTxt != null) _statusTxt.text = _es ? 'Aviso' : 'Notice';
		if (_detailTxt != null) _detailTxt.text = msg;
		if (_actionBtn != null) _actionBtn.setText(_es ? 'Continuar' : 'Continue');
	}

	function proceedToTitle()
	{
		FlxTransitionableState.skipNextTransIn = true;
		FlxTransitionableState.skipNextTransOut = true;
		MusicBeatState.switchState(new TitleState());
	}

	override function update(elapsed:Float)
	{
		super.update(elapsed);

		#if android
		if (_finished)
		{
			if (!_hadError)
			{
				_doneDelay += elapsed;
				if (_doneDelay >= 0.45)
					proceedToTitle();
			}
			return;
		}

		_pollAccum += elapsed;
		if (_pollAccum >= 0.08)
		{
			_pollAccum = 0.0;
			var p:Dynamic = mobile.StorageUtil.getExternalAssetsProgress();
			if (p != null)
			{
				var st:String = p.state != null ? Std.string(p.state) : '';
				var doneF:Int = p.doneFiles != null ? Std.int(p.doneFiles) : 0;
				var totF:Int = p.totalFiles != null ? Std.int(p.totalFiles) : 0;
				var doneB:Float = p.doneBytes != null ? Std.parseFloat(Std.string(p.doneBytes)) : 0.0;
				var totB:Float = p.totalBytes != null ? Std.parseFloat(Std.string(p.totalBytes)) : 0.0;
				var curFile:String = p.file != null ? Std.string(p.file) : '';
				var errStr:String = p.error != null ? Std.string(p.error) : '';

				var targetFrac = 0.0;
				if (totB > 0) targetFrac = doneB / totB;
				else if (totF > 0) targetFrac = doneF / totF;
				if (targetFrac < 0) targetFrac = 0;
				if (targetFrac > 1) targetFrac = 1;
				if (st == 'done') targetFrac = 1.0;
				if (targetFrac > _displayFrac) _displayFrac = targetFrac;

				var fillW = Math.max(1.0, Math.round(_barW * _displayFrac));
				if (_barFill != null) _barFill.scale.x = fillW;
				if (_pctTxt != null) _pctTxt.text = Std.int(Math.round(_displayFrac * 100)) + '%';

				if (st == 'scanning')
				{
					if (_statusTxt != null) _statusTxt.text = _es ? 'Escaneando archivos...' : 'Scanning files...';
				}
				else if (st == 'running')
				{
					var mbDone = Math.round((doneB / 1048576.0) * 10.0) / 10.0;
					var mbTot = Math.round((totB / 1048576.0) * 10.0) / 10.0;
					if (_statusTxt != null)
						_statusTxt.text = (_es ? 'Copiando: ' : 'Copying: ') + '$doneF / $totF  (${mbDone} / ${mbTot} MB)';
					if (_detailTxt != null)
						_detailTxt.text = curFile.length > 72 ? ('...' + curFile.substr(curFile.length - 69)) : curFile;
				}
				else if (st == 'done')
				{
					_finished = true;
					if (_barFill != null) _barFill.scale.x = _barW;
					if (_pctTxt != null) _pctTxt.text = '100%';
					if (_statusTxt != null) _statusTxt.text = _es ? 'Archivos listos!' : 'Assets ready!';
					if (_detailTxt != null) _detailTxt.text = '/sdcard/.UliEngine/assets/';
					backend.WeekData.invalidateCache();
				}
				else if (st == 'cancelled')
				{
					proceedToTitle();
				}
				else if (st == 'error')
				{
					var niceErr:String = (errStr == 'low_space')
						? (_es ? 'Espacio insuficiente para copiar /assets. El juego seguira funcionando usando los archivos internos.' : 'Not enough free storage to copy /assets. The game will continue using built-in assets.')
						: ((_es ? 'Error copiando archivos ($errStr). Se usaran los archivos internos.' : 'Copy error ($errStr). Built-in assets will be used.'));
					showError(niceErr);
				}
			}
		}
		#end
	}
}
