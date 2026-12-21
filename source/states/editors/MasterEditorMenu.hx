package states.editors;

import backend.WeekData;

import objects.Character;

import states.MainMenuState;
import states.FreeplayState;

class MasterEditorMenu extends MusicBeatState
{
	var options:Array<String> = [
		'Chart Editor',
		'Chart Recorder',
		'Character Editor',
		'Stage Editor',
		'Modchart Editor',
		'Week Editor',
		'Menu Character Editor',
		'Dialogue Editor',
		'Dialogue Portrait Editor',
		'Note Splash Editor',
		#if MODS_ALLOWED
		'Optimize Mods',
		#end
		'Online Multiplayer'
	];
	private var grpTexts:FlxTypedGroup<Alphabet>;
	private var directories:Array<String> = [null];

	private var curSelected = 0;
	private var curDirectory = 0;
	private var textBG:FlxSprite;
	private var directoryTxt:FlxText;

	override function create()
	{
		FlxG.camera.bgColor = FlxColor.BLACK;
		#if DISCORD_ALLOWED
		// Updating Discord Rich Presence
		DiscordClient.changePresence("Editors Main Menu", null);
		#end

		var bg = new FlxSprite().loadGraphic(Paths.image('menuDesat'));
		bg.antialiasing = ClientPrefs.data.antialiasing;
		bg.scrollFactor.set();
		bg.color = 0xFF353535;
		backend.WidescreenUtil.fitCoverBackground(bg);
		add(bg);

		grpTexts = new FlxTypedGroup<Alphabet>();
		add(grpTexts);

		var extraLbl = online.OnlineServerExt.getExtraEditorLabel();
		if (extraLbl != null && !options.contains(extraLbl))
			options.push(extraLbl);

		for (i in 0...options.length)
		{
			var leText = new Alphabet(90, 320, options[i], true);
			leText.isMenuItem = true;
			leText.targetY = i;
			grpTexts.add(leText);
			leText.snapToPosition();
		}
		
		#if MODS_ALLOWED
		textBG = new FlxSprite(0, FlxG.height - 42).makeGraphic(1, 1, 0xFF000000);
		textBG.scale.set(FlxG.width, 42);
		textBG.updateHitbox();
		textBG.alpha = 0.6;
		add(textBG);

		directoryTxt = new FlxText(textBG.x, textBG.y + 4, FlxG.width, '', 32);
		directoryTxt.setFormat(Paths.font("vcr.ttf"), 32, FlxColor.WHITE, CENTER);
		directoryTxt.scrollFactor.set();
		add(directoryTxt);
		
		for (folder in Mods.getModDirectories())
		{
			directories.push(folder);
		}

		var found:Int = directories.indexOf(Mods.currentModDirectory);
		if(found > -1) curDirectory = found;
		changeDirectory();
		#end
		changeSelection();

		FlxG.mouse.visible = false;
		super.create();
	}

	override public function onResize(Width:Int, Height:Int)
	{
		super.onResize(Width, Height);
		#if MODS_ALLOWED
		if (textBG != null)
		{
			textBG.setPosition(0, FlxG.height - 42);
			textBG.scale.set(FlxG.width, 42);
			textBG.updateHitbox();
		}
		if (directoryTxt != null && textBG != null)
		{
			directoryTxt.setPosition(textBG.x, textBG.y + 4);
			directoryTxt.fieldWidth = FlxG.width;
		}
		#end
	}

	override function closeSubState()
	{
		super.closeSubState();
		persistentUpdate = true;
		FlxG.mouse.visible = false;
	}

	override function update(elapsed:Float)
	{
		if (controls.UI_UP_P)
		{
			changeSelection(-1);
		}
		if (controls.UI_DOWN_P)
		{
			changeSelection(1);
		}
		#if MODS_ALLOWED
		if(controls.UI_LEFT_P)
		{
			changeDirectory(-1);
		}
		if(controls.UI_RIGHT_P)
		{
			changeDirectory(1);
		}
		#end

		if (controls.BACK #if android || FlxG.android.justReleased.BACK #end)
		{
			MusicBeatState.switchState(new MainMenuState());
		}

		if (controls.ACCEPT)
		{
			switch(options[curSelected]) {
				case 'Chart Editor'://felt it would be cool maybe
					FreeplayState.loadActivePreviewForChartEditor(Mods.currentModDirectory);
					LoadingState.loadAndSwitchState(new ChartingState(), false);
				case 'Chart Recorder':
					FreeplayState.loadActivePreviewForChartEditor(Mods.currentModDirectory);
					MusicBeatState.switchState(new ChartRecorderState());
				case 'Character Editor':
					LoadingState.loadAndSwitchState(new CharacterEditorState(Character.DEFAULT_CHARACTER, false));
				case 'Stage Editor':
					LoadingState.loadAndSwitchState(new StageEditorState());
				case 'Modchart Editor':
					FreeplayState.loadActivePreviewForChartEditor(Mods.currentModDirectory);
					LoadingState.loadAndSwitchState(new ModchartEditorState(), false);
				case 'Week Editor':
					MusicBeatState.switchState(new WeekEditorState());
				case 'Menu Character Editor':
					MusicBeatState.switchState(new MenuCharacterEditorState());
				case 'Dialogue Editor':
					LoadingState.loadAndSwitchState(new DialogueEditorState(), false);
				case 'Dialogue Portrait Editor':
					LoadingState.loadAndSwitchState(new DialogueCharacterEditorState(), false);
				case 'Note Splash Editor':
					MusicBeatState.switchState(new NoteSplashEditorState());
				#if MODS_ALLOWED
				case 'Optimize Mods':
					MusicBeatState.switchState(new ModOptimizerState());
				#end
				case 'Online Multiplayer':
					MusicBeatState.switchState(new online.states.OnlineMenuState());
					return;
				default:
					if (online.OnlineServerExt.tryOpenExtraEditor(options[curSelected], openSubState, function() persistentUpdate = false))
						return;
			}
			FlxG.sound.music.volume = 0;
			FreeplayState.destroyFreeplayVocals();
		}
		
		for (num => item in grpTexts.members)
		{
			item.targetY = num - curSelected;
			item.alpha = 0.6;
			if (item.targetY == 0)
				item.alpha = 1;
		}
		super.update(elapsed);
	}

	function changeSelection(change:Int = 0)
	{
		FlxG.sound.play(Paths.sound('scrollMenu'), 0.4);
		curSelected = FlxMath.wrap(curSelected + change, 0, options.length - 1);
	}

	#if MODS_ALLOWED
	function changeDirectory(change:Int = 0)
	{
		FlxG.sound.play(Paths.sound('scrollMenu'), 0.4);

		curDirectory += change;

		if(curDirectory < 0)
			curDirectory = directories.length - 1;
		if(curDirectory >= directories.length)
			curDirectory = 0;
	
		WeekData.setDirectoryFromWeek();
		if(directories[curDirectory] == null || directories[curDirectory].length < 1)
		{
			Mods.currentModDirectory = '';
			directoryTxt.text = '< No Mod Directory Loaded >';
		}
		else
		{
			Mods.currentModDirectory = directories[curDirectory];
			directoryTxt.text = '< Loaded Mod Directory: ' + Mods.currentModDirectory + ' >';
		}
		directoryTxt.text = directoryTxt.text.toUpperCase();
	}
	#end
}