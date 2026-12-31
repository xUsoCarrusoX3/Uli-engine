package options;

import states.MainMenuState;
import backend.StageData;

class OptionsState extends MusicBeatState
{
	var options:Array<String> = [
		'Note Colors',
		'Controls',
		'Adjust Delay and Combo',
		'Graphics',
		'Visuals',
		'Gameplay',
		'Mobile',
		'Online',
		'Account'
		#if TRANSLATIONS_ALLOWED , 'Language' #end
	];
	private var grpOptions:FlxTypedGroup<Alphabet>;
	private static var curSelected:Int = 0;
	public static var menuBG:FlxSprite;
	public static var onPlayState:Bool = false;
	public static var onOnlineRoom:Bool = false;

	function openSelectedSubstate(label:String) {
		switch(label)
		{
			case 'Note Colors':
				openSubState(new options.NotesColorSubState());
			case 'Controls':
				openSubState(new options.ControlsSubState());
			case 'Graphics':
				openSubState(new options.GraphicsSettingsSubState());
			case 'Visuals':
				openSubState(new options.VisualsSettingsSubState());
			case 'Gameplay':
				openSubState(new options.GameplaySettingsSubState());
			case 'Mobile':
				openSubState(new mobile.substates.MobileSettingsSubState());
			case 'Online':
				openSubState(new options.OnlineSettingsSubState());
			case 'Account':
				openSubState(new options.AccountSettingsSubState());
			case 'Adjust Delay and Combo':
				MusicBeatState.switchState(new options.NoteOffsetState());
			case 'Language':
				openSubState(new options.LanguageSubState());
		}
	}

	var selectorLeft:Alphabet;
	var selectorRight:Alphabet;
	var bg:FlxSprite;

	override function create()
	{
		#if DISCORD_ALLOWED
		DiscordClient.changePresence("Options Menu", null);
		#end

		bg = new FlxSprite().loadGraphic(Paths.image('menuDesat'));
		bg.antialiasing = ClientPrefs.data.antialiasing;
		bg.color = 0xFFea71fd;
		backend.WidescreenUtil.fitCoverBackground(bg);
		add(bg);

		grpOptions = new FlxTypedGroup<Alphabet>();
		add(grpOptions);

		var scaleVal:Float = optionScale();
		for (num => option in options)
		{
			var optionText = new Alphabet(0, 0, Language.getPhrase('options_$option', option), true);
			if (scaleVal != 1.0)
				optionText.setScale(scaleVal);
			// alphabet extends FlxSpriteGroup
			layoutOptionItem(optionText, num);
			grpOptions.add(optionText);
		}

		selectorLeft = new Alphabet(0, 0, '>', true);
		if (scaleVal != 1.0)
			selectorLeft.setScale(scaleVal);
		add(selectorLeft);
		selectorRight = new Alphabet(0, 0, '<', true);
		if (scaleVal != 1.0)
			selectorRight.setScale(scaleVal);
		add(selectorRight);

		changeSelection();
		ClientPrefs.saveSettings();

		super.create();
	}

	inline function optionScale():Float
		return (options.length > 9) ? 0.78 : ((options.length > 8) ? 0.85 : 1.0);

	function layoutOptionItem(item:Alphabet, num:Int)
	{
		if (item == null) return;
		var stepY:Float = (options.length > 9) ? 66 : ((options.length > 8) ? 74 : 92);
		item.screenCenter();
		item.y += stepY * (num - (options.length - 1) * 0.5);
	}

	function positionSelectors(item:Alphabet)
	{
		if (item == null) return;
		if (selectorLeft != null)
		{
			selectorLeft.x = item.x - selectorLeft.width - 15;
			selectorLeft.y = item.y + (item.height - selectorLeft.height) * 0.5;
		}
		if (selectorRight != null)
		{
			selectorRight.x = item.x + item.width + 15;
			selectorRight.y = item.y + (item.height - selectorRight.height) * 0.5;
		}
	}

	public function recenterLayout()
	{
		if (bg != null)
			backend.WidescreenUtil.fitCoverBackground(bg);
		if (grpOptions != null)
		{
			for (num => item in grpOptions.members)
			{
				layoutOptionItem(item, num);
				if (num == curSelected)
					positionSelectors(item);
			}
		}
	}

	override function closeSubState()
	{
		Controls.suppressBack(0.28);
		super.closeSubState();
		recenterLayout();
		ClientPrefs.saveSettings();
		#if DISCORD_ALLOWED
		DiscordClient.changePresence("Options Menu", null);
		#end
	}

	override function update(elapsed:Float) {
		super.update(elapsed);

		if (controls.UI_UP_P)
			changeSelection(-1);
		if (controls.UI_DOWN_P)
			changeSelection(1);

		var tappedSelected = false;
		if (FlxG.mouse.justPressed #if mobile && !mobile.TouchPad.isAnyPointerOver() #end)
		{
			for (num => item in grpOptions.members)
			{
				if (item == null) continue;
				if (FlxG.mouse.overlaps(item) || (Math.abs(FlxG.mouse.screenY - (item.y + item.height * 0.5)) <= 36 && Math.abs(FlxG.mouse.screenX - FlxG.width * 0.5) <= Math.max(240, item.width * 0.6)))
				{
					if (num == curSelected)
						tappedSelected = true;
					else
						changeSelection(num - curSelected);
					break;
				}
			}
		}

		if (!Controls.isBackSuppressed() && (controls.BACK #if android || FlxG.android.justReleased.BACK #end))
		{
			FlxG.sound.play(Paths.sound('cancelMenu'));
			if(onPlayState)
			{
				if (backend.CNECompact.hasPendingSong())
				{
					if (!backend.CNECompact.isActive())
					{
						onPlayState = false;
						backend.CNECompact.clearPendingSong();
						Mods.loadTopMod();
						Paths.playMenuMusic();
						if (states.PlayState.isStoryMode)
							MusicBeatState.switchState(new states.StoryMenuState());
						else
							states.LoadingState.loadFreeplay();
						return;
					}
					onPlayState = false;
					FlxG.sound.music.volume = 0;
					LoadingState.prepareToCodenameSong(true);
					LoadingState.loadAndSwitchState(new PlayState(), true, true);
					return;
				}
				if (!backend.VSliceModCompat.isActive() && states.PlayState.isVSliceSongSession)
				{
					onPlayState = false;
					states.PlayState.deathCounter = 0;
					states.PlayState.seenCutscene = false;
					states.PlayState.isVSliceSongSession = false;
					Mods.loadTopMod();
					Paths.playMenuMusic();
					if (states.PlayState.isStoryMode)
						MusicBeatState.switchState(new states.StoryMenuState());
					else
						states.LoadingState.loadFreeplay();
					return;
				}
				onPlayState = false;
				StageData.loadDirectory(PlayState.SONG);
				FlxG.sound.music.volume = 0;
				LoadingState.prepareToSong(true);
				LoadingState.loadAndSwitchState(new PlayState(), true, true);
			}
			else if (onOnlineRoom)
			{
				onOnlineRoom = false;
				MusicBeatState.switchState(new online.states.OnlineRoomState());
			}
			else if (backend.CNECompact.inModMenuMode)
			{
				MusicBeatState.switchState(backend.CNECompact.createModMenuReturnState());
			}
			else MusicBeatState.switchState(new MainMenuState());
		}
		else if (controls.ACCEPT || tappedSelected) openSelectedSubstate(options[curSelected]);
	}
	
	function changeSelection(change:Int = 0)
	{
		curSelected = FlxMath.wrap(curSelected + change, 0, options.length - 1);

		for (num => item in grpOptions.members)
		{
			item.targetY = num - curSelected;
			item.alpha = 0.6;
			if (item.targetY == 0)
			{
				item.alpha = 1;
				positionSelectors(item);
			}
		}
		FlxG.sound.play(Paths.sound('scrollMenu'));
	}

	override function destroy()
	{
		ClientPrefs.loadPrefs();
		super.destroy();
	}
}