package options;

class OnlineSettingsSubState extends BaseOptionsMenu
{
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

		var serverNames:Array<String> = online.OnlineManager.getServerPresetNames();
		var serverOption = new Option('Change Server:',
			"Choose which Online server to connect to.\nEach server keeps its own separate account session.",
			'onlineServerName',
			STRING,
			serverNames,
			'online_change_server');
		serverOption.onChange = function()
		{
			var ok:Bool = online.OnlineManager.selectServerByName(ClientPrefs.data.onlineServerName);
			if (!ok)
			{
				var fallback:String = online.OnlineManager.getSelectedServerName();
				var idx:Int = serverOption.options.indexOf(fallback);
				if (idx >= 0) serverOption.curOption = idx;
				serverOption.setValue(fallback);
				updateTextFrom(serverOption);
			}
		};
		addOption(serverOption);

		super();
	}
}
