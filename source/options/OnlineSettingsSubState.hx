package options;

import flixel.FlxG;

class OnlineSettingsSubState extends BaseOptionsMenu
{
	var changeServerOpt:Option = null;
	var openCooldown:Float = 0.0;

	public function new()
	{
		title = Language.getPhrase('online_options_menu', 'Online Settings');
		rpcTitle = 'Online Settings Menu'; // for Discord rich presence

		var option = new Option('Opponent Note Splash',
			"If unchecked, disables Note Splashes on the opponent's strums\nduring Online matches to help reduce lag.",
			'onlineOpponentNoteSplashes',
			BOOL);
		addOption(option);

		var option = new Option('Opponent V-Slice Sustain',
			"If unchecked, uses classic Psych Engine sustains (no V-Slice trails\nor hold covers) on the opponent's strums during Online matches.",
			'onlineOpponentVSliceSustains',
			BOOL);
		addOption(option);

		var option = new Option('Show Custom Skins',
			"If unchecked, hides other players' custom character skins in Online\nlobbies and matches while keeping your own skin visible.",
			'onlineCustomSkins',
			BOOL);
		addOption(option);

		changeServerOpt = new Option('Change Server >',
			"Choose which Online server to connect to.\nEach server keeps its own separate account session.",
			'onlineServerName',
			STRING,
			[online.OnlineManager.getSelectedServerName()],
			'online_change_server');
		changeServerOpt.getValue = function():Dynamic return online.OnlineManager.getSelectedServerName();
		changeServerOpt.setValue = function(_:Dynamic):Dynamic return online.OnlineManager.getSelectedServerName();
		addOption(changeServerOpt);

		super();
	}

	function openServerSelectSubState()
	{
		openCooldown = 0.2;
		var sub = new ServerSelectSubState();
		sub.onChanged = function()
		{
			if (changeServerOpt != null)
				updateTextFrom(changeServerOpt);
		};
		openSubState(sub);
	}

	override public function update(elapsed:Float)
	{
		if (openCooldown > 0)
			openCooldown -= elapsed;

		if (subState != null)
		{
			super.update(elapsed);
			return;
		}

		if (openCooldown <= 0 && curOption != null && curOption == changeServerOpt)
		{
			if (controls.ACCEPT)
			{
				openServerSelectSubState();
				return;
			}
			if (nextAccept <= 0 && FlxG.mouse.justPressed #if mobile && !mobile.TouchPad.isAnyPointerOver() #end)
			{
				if (curSelected >= 0 && curSelected < grpOptions.members.length && FlxG.mouse.overlaps(grpOptions.members[curSelected]))
				{
					openServerSelectSubState();
					return;
				}
			}
			if (controls.UI_LEFT || controls.UI_RIGHT)
			{
				var savedNext:Int = nextAccept;
				nextAccept = 2;
				super.update(elapsed);
				nextAccept = savedNext;
				return;
			}
		}

		super.update(elapsed);
	}
}
