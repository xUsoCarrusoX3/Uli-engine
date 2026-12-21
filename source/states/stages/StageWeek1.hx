package states.stages;

import states.stages.objects.*;
import objects.Character;

class StageWeek1 extends BaseStage
{
	var dadbattleBlack:BGSprite;
	var dadbattleLight:BGSprite;
	var dadbattleFog:DadBattleFog;
	var isErect:Bool = false;

	override function create()
	{
		var diff = Difficulty.getString().toLowerCase();
		isErect = (curStage == 'stageErect' || diff == 'erect' || diff == 'nightmare');

		if (isErect && Paths.image('erect/bg') != null)
		{
			var solid = new FlxSprite(-1000, -1000).makeGraphic(4000, 3000, 0xFF222026);
			solid.scrollFactor.set(0, 0);
			add(solid);

			if (!ClientPrefs.data.lowQuality)
			{
				var crowd = new BGSprite('erect/crowd', 682, 290, 0.8, 0.8, ['idle0'], true);
				add(crowd);

				var brightLightSmall = new BGSprite('erect/brightLightSmall', 967, -103, 1.2, 1.2);
				brightLightSmall.blend = ADD;
				add(brightLightSmall);
			}

			var bg = new BGSprite('erect/bg', -765, -247, 1.0, 1.0);
			add(bg);

			var server = new BGSprite('erect/server', -991, 205, 1.0, 1.0);
			add(server);

			if (!ClientPrefs.data.lowQuality)
			{
				var lightgreen = new BGSprite('erect/lightgreen', -171, 242, 1.0, 1.0);
				lightgreen.blend = ADD;
				add(lightgreen);

				var lightred = new BGSprite('erect/lightred', -101, 560, 1.0, 1.0);
				lightred.blend = ADD;
				add(lightred);

				var orangeLight = new BGSprite('erect/orangeLight', 189, -500, 1.0, 1.0);
				orangeLight.scale.set(1, 1700);
				orangeLight.updateHitbox();
				orangeLight.blend = ADD;
				add(orangeLight);
			}
			return;
		}

		var bg = new BGSprite('stageback', -600, -200, 0.9, 0.9);
		add(bg);

		var stageFront = new BGSprite('stagefront', -650, 600, 0.9, 0.9);
		stageFront.setGraphicSize(Std.int(stageFront.width * 1.1));
		stageFront.updateHitbox();
		add(stageFront);
		if(!ClientPrefs.data.lowQuality) {
			var stageLight = new BGSprite('stage_light', -125, -100, 0.9, 0.9);
			stageLight.setGraphicSize(Std.int(stageLight.width * 1.1));
			stageLight.updateHitbox();
			add(stageLight);
			var stageLight = new BGSprite('stage_light', 1225, -100, 0.9, 0.9);
			stageLight.setGraphicSize(Std.int(stageLight.width * 1.1));
			stageLight.updateHitbox();
			stageLight.flipX = true;
			add(stageLight);

			var stageCurtains = new BGSprite('stagecurtains', -500, -300, 1.3, 1.3);
			stageCurtains.setGraphicSize(Std.int(stageCurtains.width * 0.9));
			stageCurtains.updateHitbox();
			add(stageCurtains);
		}
	}

	override function createPost()
	{
		if (isErect && Paths.image('erect/bg') != null)
		{
			if (!ClientPrefs.data.lowQuality)
			{
				var lights = new BGSprite('erect/lights', -847, -245, 1.2, 1.2);
				add(lights);

				var lightAbove = new BGSprite('erect/lightAbove', 804, -117, 1.0, 1.0);
				lightAbove.blend = ADD;
				add(lightAbove);
			}

			if (ClientPrefs.data.shaders)
			{
				if (boyfriend != null) boyfriend.shader = new shaders.AdjustColorShader(12, 0, -23, 7);
				if (gf != null) gf.shader = new shaders.AdjustColorShader(-9, 0, -30, -4);
				if (dad != null) dad.shader = new shaders.AdjustColorShader(-32, 0, -33, -23);
			}
		}
	}
	override function eventPushed(event:objects.Note.EventNote)
	{
		switch(event.event)
		{
			case "Dadbattle Spotlight":
				if (isErect) return;
				dadbattleBlack = new BGSprite(null, -800, -400, 0, 0);
				dadbattleBlack.makeGraphic(Std.int(FlxG.width * 2), Std.int(FlxG.height * 2), FlxColor.BLACK);
				dadbattleBlack.alpha = 0.25;
				dadbattleBlack.visible = false;
				add(dadbattleBlack);

				dadbattleLight = new BGSprite('spotlight', 400, -400);
				dadbattleLight.alpha = 0.375;
				dadbattleLight.blend = ADD;
				dadbattleLight.visible = false;
				add(dadbattleLight);

				dadbattleFog = new DadBattleFog();
				dadbattleFog.visible = false;
				add(dadbattleFog);
		}
	}

	override function eventCalled(eventName:String, value1:String, value2:String, flValue1:Null<Float>, flValue2:Null<Float>, strumTime:Float)
	{
		switch(eventName)
		{
			case "Dadbattle Spotlight":
				if (isErect || dadbattleBlack == null || dadbattleLight == null || dadbattleFog == null) return;
				if(flValue1 == null) flValue1 = 0;
				var val = Math.round(flValue1);

				switch(val)
				{
					case 1, 2, 3: //enable and target dad
						if(val == 1) //enable
						{
							dadbattleBlack.visible = true;
							dadbattleLight.visible = true;
							dadbattleFog.visible = true;
							defaultCamZoom += 0.12;
						}

						var who:Character = dad;
						if(val > 2) who = boyfriend;
						//2 only targets dad
						dadbattleLight.alpha = 0;
						new FlxTimer().start(0.12, function(tmr:FlxTimer) {
							dadbattleLight.alpha = 0.375;
						});
						dadbattleLight.setPosition(who.getGraphicMidpoint().x - dadbattleLight.width / 2, who.y + who.height - dadbattleLight.height + 50);
						FlxTween.tween(dadbattleFog, {alpha: 0.7}, 1.5, {ease: FlxEase.quadInOut});

					default:
						dadbattleBlack.visible = false;
						dadbattleLight.visible = false;
						defaultCamZoom -= 0.12;
						FlxTween.tween(dadbattleFog, {alpha: 0}, 0.7, {onComplete: function(twn:FlxTween) dadbattleFog.visible = false});
				}
		}
	}
}