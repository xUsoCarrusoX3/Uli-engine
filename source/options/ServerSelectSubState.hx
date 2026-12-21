package options;

import backend.ClientPrefs;
import backend.Language;
import backend.WidescreenUtil;
import backend.ui.MiuixUI;
import backend.ui.MiuixUI.MiuixButton;
import flixel.FlxCamera;
import flixel.FlxG;
import flixel.FlxSprite;
import flixel.group.FlxGroup.FlxTypedGroup;
import flixel.math.FlxMath;
import flixel.text.FlxText;
import flixel.util.FlxColor;
import online.OnlineManager;

using StringTools;

class ServerSelectSubState extends MusicBeatSubstate
{
	public var onChanged:Void->Void = null;

	var grpServers:FlxTypedGroup<Alphabet> = new FlxTypedGroup<Alphabet>();
	var servers:Array<{name:String, url:String}> = [];
	var curSelected:Int = 0;
	var hintTxt:FlxText;
	var nextAccept:Float = 0.15;

	var dialogOpen:Bool = false;
	var dialogCam:FlxCamera = null;
	var dialogGroup:FlxTypedGroup<flixel.FlxBasic> = null;
	var dialogOkBtn:MiuixButton = null;

	public function new()
	{
		super();

		var bg = new FlxSprite().loadGraphic(Paths.image('menuDesat'));
		bg.color = 0xFFea71fd;
		bg.antialiasing = ClientPrefs.data.antialiasing;
		WidescreenUtil.fitCoverBackground(bg);
		add(bg);
		add(grpServers);

		servers = OnlineManager.getServerPresets();
		if (servers == null || servers.length == 0)
			servers = [{name: OnlineManager.DEFAULT_SERVER_NAME, url: OnlineManager.DEFAULT_SERVER_URL}];

		var activeName:String = OnlineManager.getSelectedServerName();
		for (i in 0...servers.length)
		{
			if (servers[i].name.toLowerCase() == activeName.toLowerCase())
			{
				curSelected = i;
				break;
			}
		}

		for (num => srv in servers)
		{
			var text = new Alphabet(0, 300, srv.name, true);
			text.isMenuItem = true;
			text.targetY = num;
			text.changeX = false;
			text.distancePerItem.y = 100;
			if (servers.length < 7)
			{
				text.changeY = false;
				text.screenCenter(Y);
				text.y += (100 * (num - (servers.length / 2))) + 45;
			}
			text.screenCenter(X);
			grpServers.add(text);
		}

		var hintBar = new FlxSprite(0, FlxG.height - 64).makeGraphic(FlxG.width, 64, 0x99000000);
		add(hintBar);
		hintTxt = new FlxText(20, FlxG.height - 46, FlxG.width - 40,
			Language.getPhrase('online_server_select_hint', 'Press ACCEPT to select a server  |  BACK to return'), 20);
		hintTxt.setFormat(Paths.font('vcr.ttf'), 20, FlxColor.WHITE, CENTER, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
		hintTxt.borderSize = 1.25;
		add(hintTxt);

		changeSelected(0);
	}

	override function update(elapsed:Float)
	{
		super.update(elapsed);

		if (dialogOpen)
		{
			if (controls.BACK || controls.ACCEPT || FlxG.keys.justPressed.ESCAPE || FlxG.keys.justPressed.ENTER)
			{
				FlxG.sound.play(Paths.sound('cancelMenu'), 0.6);
				closeInfoDialog();
			}
			return;
		}

		if (nextAccept > 0)
			nextAccept -= elapsed;

		var mult:Int = (FlxG.keys.pressed.SHIFT) ? 4 : 1;
		if (controls.UI_UP_P)
			changeSelected(-1 * mult);
		if (controls.UI_DOWN_P)
			changeSelected(1 * mult);
		if (FlxG.mouse.wheel != 0)
			changeSelected(-Std.int(FlxG.mouse.wheel) * mult);

		if (controls.BACK)
		{
			FlxG.sound.play(Paths.sound('cancelMenu'));
			close();
			return;
		}

		if (nextAccept <= 0 && FlxG.mouse.justPressed #if mobile && !mobile.TouchPad.isAnyPointerOver() #end)
		{
			for (i in 0...grpServers.members.length)
			{
				var item = grpServers.members[i];
				if (item != null && FlxG.mouse.overlaps(item))
				{
					if (curSelected == i)
					{
						selectCurrentServer();
					}
					else
					{
						changeSelected(i - curSelected);
					}
					return;
				}
			}
		}

		if (nextAccept <= 0 && controls.ACCEPT)
		{
			selectCurrentServer();
		}
	}

	function selectCurrentServer()
	{
		if (curSelected < 0 || curSelected >= servers.length) return;
		var srv = servers[curSelected];
		FlxG.sound.play(Paths.sound('confirmMenu'), 0.6);

		var hasUrl:Bool = (curSelected == 0) || (srv.url != null && srv.url.trim().length > 0);
		OnlineManager.selectServerByName(srv.name);
		if (onChanged != null) onChanged();

		if (!hasUrl)
		{
			showMissingUrlDialog(srv.name);
			return;
		}
		close();
	}

	function showMissingUrlDialog(serverName:String)
	{
		closeInfoDialog();
		dialogOpen = true;
		FlxG.mouse.visible = true;

		backend.ui.SystemTheme.sync();
		dialogCam = new FlxCamera();
		dialogCam.bgColor = MiuixUI.COL_WINDOW_DIM;
		FlxG.cameras.add(dialogCam, false);

		dialogGroup = new FlxTypedGroup<flixel.FlxBasic>();
		dialogGroup.cameras = [dialogCam];
		add(dialogGroup);

		var cardW:Int = Std.int(Math.min(FlxG.width - 96, 460));
		var cardH:Int = 208;
		var cx:Float = Math.floor((FlxG.width - cardW) * 0.5);
		var cy:Float = Math.floor((FlxG.height - cardH) * 0.5);

		var card = MiuixUI.makeRoundedSprite(cx, cy, cardW, cardH, MiuixUI.COL_CARD, 24, MiuixUI.COL_OUTLINE, 1.0, dialogCam);
		dialogGroup.add(card);

		var titleTxt = MiuixUI.makeText(cx + 28, cy + 28, cardW - 56, serverName, 22, MiuixUI.COL_ON_SURFACE, true, LEFT, dialogCam);
		dialogGroup.add(titleTxt);

		var bodyStr = Language.getPhrase('online_server_no_url', 'This server does not have a URL configured yet.');
		var bodyTxt = MiuixUI.makeText(cx + 28, cy + 68, cardW - 56, bodyStr, 15, MiuixUI.COL_SUMMARY, false, LEFT, dialogCam);
		dialogGroup.add(bodyTxt);

		var btnW:Int = 132;
		var btnH:Int = 44;
		dialogOkBtn = new MiuixButton(cx + cardW - btnW - 24, cy + cardH - btnH - 22, btnW, btnH,
			Language.getPhrase('ok', 'OK'),
			function()
			{
				FlxG.sound.play(Paths.sound('cancelMenu'), 0.6);
				closeInfoDialog();
			},
			MiuixUI.COL_PRIMARY, MiuixUI.COL_PRIMARY_HOVER, FlxColor.WHITE, 14, 14, dialogCam);
		dialogGroup.add(dialogOkBtn);
	}

	function closeInfoDialog()
	{
		if (dialogGroup != null)
		{
			remove(dialogGroup, true);
			dialogGroup.destroy();
			dialogGroup = null;
		}
		dialogOkBtn = null;
		if (dialogCam != null)
		{
			FlxG.cameras.remove(dialogCam, true);
			dialogCam = null;
		}
		dialogOpen = false;
		nextAccept = 0.15;
	}

	function changeSelected(change:Int = 0)
	{
		if (servers.length == 0) return;
		curSelected = FlxMath.wrap(curSelected + change, 0, servers.length - 1);
		for (num => item in grpServers)
		{
			item.targetY = num - curSelected;
			item.alpha = (num == curSelected) ? 1.0 : 0.55;
		}
		if (change != 0)
			FlxG.sound.play(Paths.sound('scrollMenu'), 0.6);
	}

	override function destroy()
	{
		closeInfoDialog();
		super.destroy();
	}
}
