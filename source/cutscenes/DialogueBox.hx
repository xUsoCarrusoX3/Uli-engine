package cutscenes;

import flixel.addons.text.FlxTypeText;
import backend.Song;

class DialogueBox extends FlxSpriteGroup
{
	var box:FlxSprite;

	var curCharacter:String = '';

	var dialogueList:Array<String> = [];

	// SECOND DIALOGUE FOR THE PIXEL SHIT INSTEAD???
	var swagDialogue:FlxTypeText;

	public var finishThing:Void->Void;
	public var nextDialogueThing:Void->Void = null;
	public var skipDialogueThing:Void->Void = null;

	var portraitLeft:FlxSprite;
	var portraitRight:FlxSprite;
	var portraitLeftAlt:FlxSprite;
	var portraitPico:FlxSprite;
	var portraitPicoPeeved:FlxSprite;
	var portraitNene:FlxSprite;
	var portraitNenePeeved:FlxSprite;

	var handSelect:FlxSprite;
	var bgFade:FlxSprite;
	var skipText:FlxText;

	var songName:String = Paths.formatToSongPath(Song.loadedSongName);
	public function new(talkingRight:Bool = true, ?dialogueList:Array<String>)
	{
		super();

		bgFade = new FlxSprite(-200, -200).makeGraphic(Std.int(FlxG.width * 1.3), Std.int(FlxG.height * 1.3), 0xFFB3DFd8);
		bgFade.scrollFactor.set();
		bgFade.alpha = 0;
		add(bgFade);

		new FlxTimer().start(0.83, function(tmr:FlxTimer)
		{
			bgFade.alpha += (1 / 5) * 0.7;
			if (bgFade.alpha > 0.7)
				bgFade.alpha = 0.7;
		}, 5);

		box = new FlxSprite(-20, 45);
		
		var hasDialog = true;
		switch (songName)
		{
			case 'senpai':
				box.frames = Paths.getSparrowAtlas('weeb/pixelUI/dialogueBox-pixel');
				box.animation.addByPrefix('normalOpen', 'Text Box Appear', 24, false);
				box.animation.addByIndices('normal', 'Text Box Appear instance 1', [4], '', 24);
			case 'roses':
				box.frames = Paths.getSparrowAtlas('weeb/pixelUI/dialogueBox-senpaiMad');
				box.animation.addByPrefix('normalOpen', 'SENPAI ANGRY IMPACT SPEECH', 24, false);
				box.animation.addByIndices('normal', 'SENPAI ANGRY IMPACT SPEECH instance 1', [4], '', 24);
			case 'thorns':
				box.frames = Paths.getSparrowAtlas('weeb/pixelUI/dialogueBox-evil');
				box.animation.addByPrefix('normalOpen', 'Spirit Textbox spawn', 24, false);
				box.animation.addByIndices('normal', 'Spirit Textbox spawn instance 1', [11], '', 24);

				var face = new FlxSprite(320, 170).loadGraphic(Paths.image('weeb/spiritFaceForward'));
				face.setGraphicSize(Std.int(face.width * 6));
				add(face);
			default:
				hasDialog = false;
		}

		this.dialogueList = dialogueList;
		
		if (!hasDialog)
			return;
		
		portraitLeft = new FlxSprite(-20, 40);
		portraitLeft.frames = Paths.getSparrowAtlas('weeb/senpaiPortrait');
		portraitLeft.animation.addByPrefix('enter', 'Senpai Portrait Enter', 24, false);
		portraitLeft.setGraphicSize(Std.int(portraitLeft.width * PlayState.daPixelZoom * 0.9));
		portraitLeft.updateHitbox();
		portraitLeft.scrollFactor.set();
		add(portraitLeft);
		portraitLeft.visible = false;

		portraitRight = new FlxSprite(0, 40);
		portraitRight.frames = Paths.getSparrowAtlas('weeb/bfPortrait');
		portraitRight.animation.addByPrefix('enter', 'Boyfriend portrait enter', 24, false);
		portraitRight.setGraphicSize(Std.int(portraitRight.width * PlayState.daPixelZoom * 0.9));
		portraitRight.updateHitbox();
		portraitRight.scrollFactor.set();
		add(portraitRight);
		portraitRight.visible = false;

		inline function makeExtraPortrait(path:String, px:Float, py:Float):FlxSprite
		{
			var fr = Paths.getSparrowAtlas(path);
			if (fr == null) return null;
			var sp = new FlxSprite(px, py);
			sp.frames = fr;
			sp.animation.addByPrefix('enter', 'portraitEnter', 24, false);
			sp.animation.play('enter', true);
			sp.setGraphicSize(Std.int(sp.width * PlayState.daPixelZoom * 0.9));
			sp.updateHitbox();
			if (sp.frame != null && sp.frame.frame != null)
			{
				// Align visual bottom flush with the top edge of the dialogue box (~448),
				// compensating for positive frameY offsets on V-Slice pixel portrait sheets.
				sp.y = 448 - (sp.frame.offset.y + sp.frame.frame.height) * sp.scale.y;
			}
			sp.scrollFactor.set();
			sp.antialiasing = false;
			sp.visible = false;
			add(sp);
			return sp;
		}
		portraitLeftAlt = makeExtraPortrait('weeb/portrait-senpai-bwuh', 140, 110);
		portraitPico = makeExtraPortrait('weeb/portrait-pico', 780, 120);
		portraitPicoPeeved = makeExtraPortrait('weeb/portrait-pico-peeved', 780, 120);
		portraitNene = makeExtraPortrait('weeb/portrait-nene', 760, 120);
		portraitNenePeeved = makeExtraPortrait('weeb/portrait-nene-peeved', 760, 120);
		
		box.animation.play('normalOpen');
		box.setGraphicSize(Std.int(box.width * PlayState.daPixelZoom * 0.9));
		box.updateHitbox();
		add(box);

		box.screenCenter(X);
		portraitLeft.screenCenter(X);

		handSelect = new FlxSprite(1042, 590).loadGraphic(Paths.image('weeb/pixelUI/hand_textbox'));
		handSelect.setGraphicSize(Std.int(handSelect.width * PlayState.daPixelZoom * 0.9));
		handSelect.updateHitbox();
		handSelect.visible = false;
		add(handSelect);

		swagDialogue = new FlxTypeText(240, 500, Std.int(FlxG.width * 0.6), '', 32);
		swagDialogue.font = Paths.font('pixel-latin.ttf');
		swagDialogue.color = 0xFF3F2021;
		swagDialogue.sounds = [FlxG.sound.load(Paths.sound('pixelText'), 0.6)];
		swagDialogue.borderStyle = SHADOW;
		swagDialogue.borderColor = 0xFFD89494;
		swagDialogue.shadowOffset.set(2, 2);
		add(swagDialogue);

		skipText = new FlxText(FlxG.width - 320, FlxG.height - 30, 300, Language.getPhrase('dialogue_skip', 'Press BACK to Skip'), 16);
		skipText.setFormat(null, 16, FlxColor.WHITE, RIGHT, OUTLINE_FAST, FlxColor.BLACK);
		skipText.borderSize = 2;
		add(skipText);
	}

	var dialogueOpened:Bool = false;
	var dialogueStarted:Bool = false;
	var dialogueEnded:Bool = false;

	override function update(elapsed:Float)
	{
		// HARD CODING CUZ IM STUPDI
		super.update(elapsed);

		switch(songName)
		{
			case 'roses':
				portraitLeft.visible = false;
			case 'thorns':
				portraitLeft.visible = false;
				swagDialogue.color = FlxColor.WHITE;
				swagDialogue.borderStyle = NONE;
		}

		if (box.animation.curAnim != null && box.animation.curAnim.name == 'normalOpen' && box.animation.curAnim.finished)
		{
			box.animation.play('normal');
			dialogueOpened = true;
		}

		if (dialogueOpened && !dialogueStarted)
		{
			startDialogue();
			dialogueStarted = true;
		}

		if(Controls.instance.BACK)
		{
			if (dialogueStarted && !isEnding)
			{
				dialogueCompleted();
				FlxG.sound.play(Paths.sound('clickText'), 0.8);
			}
		}
		else if(Controls.instance.ACCEPT)
		{
			if (dialogueEnded)
			{
				if (dialogueList[1] == null && dialogueList[0] != null)
				{
					if (!isEnding)
						dialogueCompleted();
				}
				else
				{
					dialogueList.remove(dialogueList[0]);
					startDialogue();
					FlxG.sound.play(Paths.sound('clickText'), 0.8);
				}
			}
			else if (dialogueStarted)
			{
				FlxG.sound.play(Paths.sound('clickText'), 0.8);
				swagDialogue.skip();
				
				if(skipDialogueThing != null) {
					skipDialogueThing();
				}
			}
		}
	}

	var isEnding:Bool = false;
	function dialogueCompleted()
	{
		isEnding = true;
		FlxG.sound.play(Paths.sound('clickText'), 0.8);	

		if (songName == 'senpai' || songName == 'thorns')
			FlxG.sound.music.fadeOut(1.5, 0, (_) -> FlxG.sound.music.stop());

		new FlxTimer().start(0.2, function(tmr:FlxTimer)
		{
			box.alpha -= 1 / 5;
			bgFade.alpha -= 1 / 5 * 0.7;
			portraitLeft.visible = false;
			portraitRight.visible = false;
			if (portraitLeftAlt != null) portraitLeftAlt.visible = false;
			if (portraitPico != null) portraitPico.visible = false;
			if (portraitPicoPeeved != null) portraitPicoPeeved.visible = false;
			if (portraitNene != null) portraitNene.visible = false;
			if (portraitNenePeeved != null) portraitNenePeeved.visible = false;
			swagDialogue.alpha -= 1 / 5;
			handSelect.alpha -= 1 / 5;
		}, 5);

		swagDialogue.skip();
		skipText.visible = false;
		new FlxTimer().start(1.5, function(tmr:FlxTimer)
		{
			finishThing();
			kill();
		});
	}

	function startDialogue()
	{
		cleanDialog();
		// var theDialog:Alphabet = new Alphabet(0, 70, dialogueList[0], false, true);
		// dialogue = theDialog;
		// add(theDialog);

		// swagDialogue.text = ;
		swagDialogue.resetText(dialogueList[0]);
		swagDialogue.start(0.04, true);
		swagDialogue.completeCallback = function() {
			handSelect.visible = true;
			dialogueEnded = true;
		};

		handSelect.visible = false;
		dialogueEnded = false;
		inline function hideAllPortraits()
		{
			portraitLeft.visible = false;
			portraitRight.visible = false;
			if (portraitLeftAlt != null) portraitLeftAlt.visible = false;
			if (portraitPico != null) portraitPico.visible = false;
			if (portraitPicoPeeved != null) portraitPicoPeeved.visible = false;
			if (portraitNene != null) portraitNene.visible = false;
			if (portraitNenePeeved != null) portraitNenePeeved.visible = false;
		}
		switch (curCharacter)
		{
			case 'dad':
				hideAllPortraits();
				if (songName == 'senpai')
				{
					portraitLeft.visible = true;
					portraitLeft.animation.play('enter', true);
				}
			case 'senpai-bwuh':
				hideAllPortraits();
				if (portraitLeftAlt != null)
				{
					portraitLeftAlt.visible = true;
					portraitLeftAlt.animation.play('enter', true);
				}
				else if (songName == 'senpai')
				{
					portraitLeft.visible = true;
					portraitLeft.animation.play('enter', true);
				}
			case 'bf':
				hideAllPortraits();
				portraitRight.visible = true;
				portraitRight.animation.play('enter', true);
			case 'pico':
				hideAllPortraits();
				if (portraitPico != null)
				{
					portraitPico.visible = true;
					portraitPico.animation.play('enter', true);
				}
			case 'pico-peeved':
				hideAllPortraits();
				if (portraitPicoPeeved != null)
				{
					portraitPicoPeeved.visible = true;
					portraitPicoPeeved.animation.play('enter', true);
				}
			case 'nene':
				hideAllPortraits();
				if (portraitNene != null)
				{
					portraitNene.visible = true;
					portraitNene.animation.play('enter', true);
				}
			case 'nene-peeved':
				hideAllPortraits();
				if (portraitNenePeeved != null)
				{
					portraitNenePeeved.visible = true;
					portraitNenePeeved.animation.play('enter', true);
				}
		}
		if(nextDialogueThing != null)
			nextDialogueThing();
	}

	function cleanDialog()
	{
		var splitName:Array<String> = dialogueList[0].split(':');
		curCharacter = splitName[1];
		dialogueList[0] = dialogueList[0].substr(splitName[1].length + 2).trim();
	}
}
