package options;

import objects.Character;

class GraphicsSettingsSubState extends BaseOptionsMenu
{
	var antialiasingOption:Int;
	var framerateOption:Option = null;
	var boyfriend:Character = null;
	public function new()
	{
		title = Language.getPhrase('graphics_menu', 'Graphics Settings');
		rpcTitle = 'Graphics Settings Menu'; //for Discord Rich Presence

		var prevBypass:Bool = Paths.bypassMods;
		Paths.bypassMods = true;
		try
		{
			boyfriend = new Character(840, 170, 'bf', true);
		}
		catch (e:Dynamic)
		{
			Paths.bypassMods = prevBypass;
			throw e;
		}
		Paths.bypassMods = prevBypass;
		boyfriend.setGraphicSize(Std.int(boyfriend.width * 0.75));
		boyfriend.updateHitbox();
		boyfriend.dance();
		boyfriend.animation.finishCallback = function (name:String) boyfriend.dance();
		boyfriend.visible = false;
		boyfriend.active = false;

		//I'd suggest using "Low Quality" as an example for making your own option since it is the simplest here
		var option = new Option('Low Quality', //Name
			'If checked, disables some background details,\ndecreases loading times and improves performance.', //Description
			'lowQuality', //Save data variable name
			BOOL); //Variable type
		addOption(option);

		var option = new Option('Anti-Aliasing',
			'If unchecked, disables anti-aliasing, increases performance\nat the cost of sharper visuals.',
			'antialiasing',
			BOOL);
		option.onChange = onChangeAntiAliasing; //Changing onChange is only needed if you want to make a special interaction after it changes the value
		addOption(option);
		antialiasingOption = optionsArray.length-1;

		var option = new Option('Shaders', //Name
			"If unchecked, disables shaders.\nIt's used for some visual effects, and also CPU intensive for weaker PCs.", //Description
			'shaders',
			BOOL);
		addOption(option);

		var option = new Option('Shader Quality:',
			"Controls internal resolution for camera shaders.\nBalanced (720p) looks 100% identical to game art while saving huge GPU/VRAM on phones & 1080p+ screens.",
			'shaderQuality',
			STRING,
			['High', 'Balanced', 'Low', 'Ultra Low']);
		option.onChange = ClientPrefs.applyShaderQuality;
		addOption(option);

		var option = new Option('Render Resolution:',
			"Caps the final screen render resolution while keeping UI touch hitboxes & camera shaders 1:1 exact.\nHD+ (900p) / HD (720p) gives huge GPU, heat & battery savings; 480p / 360p helps low-end devices.",
			'renderQuality',
			STRING,
			['Native', 'HD+ (900p)', 'HD (720p)', 'Performance (540p)', 'Low (480p)', 'Potato (360p)']);
		option.onChange = ClientPrefs.applyRenderQuality;
		addOption(option);

		var option = new Option('GPU Caching', //Name
			"If checked, allows the GPU to be used for caching textures, decreasing RAM usage.\nDon't turn this on if you have a shitty Graphics Card.", //Description
			'cacheOnGPU',
			BOOL);
		addOption(option);

		#if (lime_cffi && lime_vorbis)
		var option = new Option('Audio Streaming',
			"Streams long OGG song tracks from disk instead of decoding full PCM into RAM.\nSaves 40-100 MB per song on low-RAM devices (disables speaker visualizer).",
			'audioStreaming',
			BOOL);
		addOption(option);
		#end

		var option = new Option('Texture Streaming',
			"Streams large textures progressively from soft low-res to HD on GPU.\nSaves significant RAM on low-memory devices.",
			'textureStreaming',
			BOOL,
			null,
			'texture_streaming');
		addOption(option);

		#if !html5 //Apparently other framerates isn't correctly supported on Browser? Probably it has some V-Sync shit enabled by default, idk
		var unlockOption = new Option('Unlock Frames',
			'If checked, unlocks the framerate cap (disables the Framerate limit below).',
			'unlockFramerate',
			BOOL);
		unlockOption.onChange = onChangeUnlockFramerate;
		addOption(unlockOption);

		var option = new Option('Framerate',
			"Pretty self explanatory, isn't it?",
			'framerate',
			INT);
		option.disabled = ClientPrefs.data.unlockFramerate;
		framerateOption = option;
		addOption(option);

		var refreshRate:Int = FlxG.stage.application.window.displayMode.refreshRate;
		option.minValue = 30;
		option.maxValue = 240;
		option.defaultValue = Std.int(FlxMath.bound(refreshRate, 60, option.maxValue));
		option.displayFormat = '%v FPS';
		option.onChange = onChangeFramerate;
		#end

		var option = new Option('Reduce Motion',
			'If checked, skips menu transitions, flickers, and intro/confirm delays for instant navigation.',
			'reduceMotion',
			BOOL);
		addOption(option);

		super();
		insert(1, boyfriend);
	}

	function onChangeAntiAliasing()
	{
		for (sprite in members)
		{
			var sprite:FlxSprite = cast sprite;
			if(sprite != null && (sprite is FlxSprite) && !(sprite is FlxText)) {
				sprite.antialiasing = ClientPrefs.data.antialiasing;
			}
		}
	}

	function onChangeUnlockFramerate()
	{
		if (framerateOption != null)
			framerateOption.disabled = ClientPrefs.data.unlockFramerate;
		ClientPrefs.applyFramerate();
		refreshOptionStates();
	}

	function onChangeFramerate()
	{
		ClientPrefs.applyFramerate();
	}

	override function changeSelection(change:Int = 0)
	{
		super.changeSelection(change);
		boyfriend.visible = (antialiasingOption == curSelected);
		boyfriend.active = boyfriend.visible;
	}
}