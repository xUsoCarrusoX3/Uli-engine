package online.substates;

import backend.Language;
import backend.Paths;
import backend.UpdateChecker;
import backend.ui.MiuixUI;
import backend.ui.MiuixUI.MiuixButton;
import flixel.FlxCamera;
import flixel.FlxG;
import flixel.text.FlxText;
import flixel.util.FlxColor;
import online.OnlineUiKit;
import states.MainMenuState;
import substates.OutdatedSubState;

using StringTools;

class OnlineServerUpdateSubState extends MusicBeatSubstate
{
	var _latestVer:String;
	var _onBackToMenu:Void->Void;

	var overlayCam:FlxCamera;
	var checkBtn:MiuixButton;
	var statusTxt:FlxText;
	var _checking:Bool = false;

	public function new(?latestVersion:String = '', ?onBackToMenu:Void->Void)
	{
		super();
		_latestVer = (latestVersion != null) ? latestVersion.trim() : '';
		_onBackToMenu = onBackToMenu;
	}

	static function langCode():String
	{
		try
		{
			var lang = backend.ClientPrefs.data.language;
			if (lang != null) return lang.toLowerCase();
		}
		catch (_:Dynamic) {}
		return 'en-us';
	}

	static function tr(en:String, es:String, ?ja:String, ?zh:String, ?pt:String):String
	{
		var l = langCode();
		if (l.startsWith('es')) return es;
		if (l.startsWith('ja') && ja != null) return ja;
		if (l.startsWith('zh') && zh != null) return zh;
		if (l.startsWith('pt') && pt != null) return pt;
		return en;
	}

	override function create()
	{
		super.create();
		FlxG.mouse.visible = true;

		overlayCam = new backend.PsychCamera();
		overlayCam.bgColor = !OnlineUiKit.isDarkMode ? 0x66000000 : 0xAA000000;
		FlxG.cameras.add(overlayCam, false);
		cameras = [overlayCam];

		var cardW = Std.int(Math.min(FlxG.width - 72, 560));
		var cardH = 286;
		var cx:Float = Math.floor((FlxG.width - cardW) * 0.5);
		var cy:Float = Math.floor((FlxG.height - cardH) * 0.5);

		add(OnlineUiKit.makeGlassPanel(cx, cy, cardW, cardH, OnlineUiKit.BG_PANEL_SOLID, 20, OnlineUiKit.BORDER_SUBTLE, 1.0, false, overlayCam));

		var titleStr:String = tr(
			'Room closed due to update',
			'La sala se cerró por actualización',
			'アップデートのためルームを終了しました',
			'因引擎更新，房间已关闭'
		);
		add(MiuixUI.makeText(cx + 24, cy + 26, cardW - 48, titleStr, 21, OnlineUiKit.TXT_PRIMARY, true, LEFT, overlayCam));

		var verSuffix = _latestVer.length > 0 ? ' ($_latestVer)' : '';
		var bodyStr:String = tr(
			'Uli Engine was updated$verSuffix and the online server now runs on the latest build.\nYou can check for updates now or head back to the menu.',
			'Uli Engine se actualizó$verSuffix y el servidor online ahora usa la versión más reciente.\nPuedes buscar actualizaciones ahora o volver al menú principal.',
			'Uli Engine は$verSuffix へ更新され、オンラインサーバーも最新ビルドで稼働しています。\n今すぐアップデートを確認するか、メニューへ戻ることができます。',
			'Uli Engine 已更新$verSuffix，联机服务器现已运行最新版本。\n你可以立即检查更新或返回主菜单。'
		);
		add(MiuixUI.makeText(cx + 24, cy + 68, cardW - 48, bodyStr, 13, OnlineUiKit.TXT_SECONDARY, false, LEFT, overlayCam));

		statusTxt = MiuixUI.makeText(cx + 24, cy + 168, cardW - 48, '', 12, OnlineUiKit.ACCENT_BLUE_TXT, true, LEFT, overlayCam);
		add(statusTxt);

		var btnY:Float = cy + cardH - 64;
		var gap = 14;
		var btnW = Std.int((cardW - 48 - gap) * 0.5);

		var menuBtn = OnlineUiKit.styleMiuixSecondary(new MiuixButton(
			cx + 24, btnY, btnW, 42,
			tr('Back to Menu', 'Volver al menú', 'メニューへ戻る', '返回菜单'),
			onReturnMenu,
			OnlineUiKit.BTN_SECONDARY, OnlineUiKit.BTN_SECONDARY_HOVER, OnlineUiKit.BTN_SECONDARY_TXT,
			12, 13, overlayCam
		), 12);
		add(menuBtn);

		checkBtn = OnlineUiKit.styleMiuixPrimary(new MiuixButton(
			cx + 24 + btnW + gap, btnY, btnW, 42,
			tr('Check for Updates', 'Buscar actualizaciones', 'アップデート確認', '检查更新'),
			onCheckUpdates,
			OnlineUiKit.ACCENT_BLUE, OnlineUiKit.ACCENT_BLUE_HOVER, 0xFFFFFFFF,
			12, 13, overlayCam
		), 12);
		add(checkBtn);
	}

	var _checkElapsed:Float = 0;

	function onCheckUpdates()
	{
		if (_checking) return;
		_checking = true;
		_checkElapsed = 0;
		if (checkBtn != null)
		{
			checkBtn.enabled = false;
			checkBtn.setText(tr('Checking...', 'Buscando...', '確認中...', '检查中...'));
		}
		if (statusTxt != null)
		{
			statusTxt.color = OnlineUiKit.ACCENT_CYAN;
			statusTxt.text = tr('Checking GitHub Releases...', 'Buscando última versión...', '最新リリースを確認中...', '正在检查最新版本...');
		}
		FlxG.sound.play(Paths.sound('confirmMenu'), 0.55);

		UpdateChecker.checkAsync(true);
	}

	function onReturnMenu()
	{
		FlxG.sound.play(Paths.sound('cancelMenu'), 0.55);
		close();
		if (_onBackToMenu != null)
		{
			_onBackToMenu();
		}
		else
		{
			FlxG.sound.playMusic(Paths.music('freakyMenu'));
			backend.MusicBeatState.switchState(new MainMenuState());
		}
	}

	override function update(elapsed:Float)
	{
		super.update(elapsed);
		if (_checking)
		{
			_checkElapsed += elapsed;
			var info = UpdateChecker.result;
			if (info != null && info.checked && info.updateAvailable)
			{
				_checking = false;
				close();
				if (FlxG.state != null)
					FlxG.state.openSubState(new OutdatedSubState());
				return;
			}
			else if (_checkElapsed >= 3.5 && info != null && info.checked)
			{
				_checking = false;
				if (checkBtn != null)
				{
					checkBtn.enabled = true;
					checkBtn.setText(tr('Check for Updates', 'Buscar actualizaciones', 'アップデート確認', '检查更新'));
				}
				if (statusTxt != null)
				{
					statusTxt.color = OnlineUiKit.ACCENT_AMBER_TXT;
					statusTxt.text = tr(
						'Release is still propagating — try again in a moment.',
						'La actualización aún se está propagando — intenta en un momento.',
						'リリースを反映中です — しばらくしてからもう一度お試しください。',
						'版本仍在同步中，请稍后再试。'
					);
				}
			}
		}
		if (controls.BACK #if android || FlxG.android.justReleased.BACK #end)
			onReturnMenu();
	}

	override function destroy()
	{
		super.destroy();
		if (overlayCam != null)
		{
			FlxG.cameras.remove(overlayCam, true);
			overlayCam = null;
		}
	}
}
