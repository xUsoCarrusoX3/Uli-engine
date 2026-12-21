package states.editors.content;

import backend.StageData.StageFile;

class StageBaseTemplates
{
	public static final BASE_STAGES:Array<String> = [
		'stage', 'stageErect',
		'spooky', 'spookyErect',
		'philly', 'phillyErect',
		'limo', 'limoErect',
		'mall', 'mallErect', 'mallEvil',
		'school', 'schoolErect', 'schoolEvil',
		'tank', 'tankErect',
		'phillyStreets', 'phillyStreetsErect'
	];

	public static inline function isBaseStage(name:String):Bool
	{
		return name != null && BASE_STAGES.contains(name);
	}

	static inline function mkSpr(name:String, image:String, x:Float, y:Float, sx:Float = 1, sy:Float = 1, scrX:Float = 1, scrY:Float = 1, flipX:Bool = false, aa:Bool = true, blend:String = 'normal'):Dynamic
	{
		var obj:Dynamic = {
			type: 'sprite',
			name: name,
			image: image,
			x: x,
			y: y,
			scale: [sx, sy],
			scroll: [scrX, scrY],
			alpha: 1,
			angle: 0,
			color: 'FFFFFF',
			flipX: flipX,
			flipY: false,
			antialiasing: aa,
			filters: 3
		};
		if (blend != 'normal') obj.blend = blend;
		return obj;
	}

	static inline function mkAnim(name:String, image:String, x:Float, y:Float, animPrefix:String, sx:Float = 1, sy:Float = 1, scrX:Float = 1, scrY:Float = 1, fps:Int = 24, aa:Bool = true):Dynamic
	{
		return {
			type: 'animatedSprite',
			name: name,
			image: image,
			x: x,
			y: y,
			scale: [sx, sy],
			scroll: [scrX, scrY],
			alpha: 1,
			angle: 0,
			color: 'FFFFFF',
			flipX: false,
			flipY: false,
			antialiasing: aa,
			filters: 3,
			firstAnimation: 'idle',
			animations: [
				{anim: 'idle', name: animPrefix, fps: fps, loop: true, indices: [], offsets: [0, 0]}
			]
		};
	}

	static inline function mkBox(name:String, x:Float, y:Float, w:Int, h:Int, colorHex:String, scrX:Float = 0, scrY:Float = 0):Dynamic
	{
		return {
			type: 'square',
			name: name,
			x: x,
			y: y,
			scale: [w, h],
			scroll: [scrX, scrY],
			alpha: 1,
			angle: 0,
			color: colorHex,
			filters: 3
		};
	}

	public static function populateIfEmpty(stageName:String, stageJson:StageFile):Bool
	{
		if (stageJson == null || stageName == null) return false;
		if (stageJson.objects != null && stageJson.objects.length > 0) return false;

		var objs:Array<Dynamic> = switch (stageName)
		{
			case 'stage':
				if (stageJson.directory == null || stageJson.directory == '') stageJson.directory = 'week1';
				[
					mkSpr('stageback', 'stageback', -600, -200, 1, 1, 0.9, 0.9),
					mkSpr('stagefront', 'stagefront', -650, 600, 1.1, 1.1, 0.9, 0.9),
					mkSpr('stage_light_left', 'stage_light', -125, -100, 1.1, 1.1, 0.9, 0.9, false),
					mkSpr('stage_light_right', 'stage_light', 1225, -100, 1.1, 1.1, 0.9, 0.9, true),
					mkSpr('stagecurtains', 'stagecurtains', -500, -300, 0.9, 0.9, 1.3, 1.3),
					{type: 'gf'},
					{type: 'dad'},
					{type: 'boyfriend'}
				];

			case 'stageErect':
				if (stageJson.directory == null || stageJson.directory == '') stageJson.directory = 'week1';
				[
					mkBox('backdrop', -1000, -1000, 4000, 3000, '222026', 0, 0),
					mkAnim('erect_crowd', 'erect/crowd', 682, 290, 'idle0', 1, 1, 0.8, 0.8),
					mkSpr('brightLightSmall', 'erect/brightLightSmall', 967, -103, 1, 1, 1.2, 1.2, false, true, 'add'),
					mkSpr('erect_bg', 'erect/bg', -765, -247, 1, 1, 1, 1),
					mkSpr('erect_server', 'erect/server', -991, 205, 1, 1, 1, 1),
					mkSpr('lightgreen', 'erect/lightgreen', -171, 242, 1, 1, 1, 1, false, true, 'add'),
					mkSpr('lightred', 'erect/lightred', -101, 560, 1, 1, 1, 1, false, true, 'add'),
					{type: 'gf'},
					{type: 'dad'},
					{type: 'boyfriend'},
					mkSpr('erect_lights', 'erect/lights', -847, -245, 1, 1, 1.2, 1.2),
					mkSpr('lightAbove', 'erect/lightAbove', 804, -117, 1, 1, 1, 1, false, true, 'add')
				];

			case 'spooky':
				if (stageJson.directory == null || stageJson.directory == '') stageJson.directory = 'week2';
				[
					mkBox('backdrop', -1500, -1000, 5500, 3500, '242336', 0, 0),
					mkAnim('halloween_bg', 'halloween_bg', -200, -100, 'halloweem bg0', 1, 1, 1, 1),
					{type: 'gf'},
					{type: 'dad'},
					{type: 'boyfriend'}
				];

			case 'spookyErect':
				if (stageJson.directory == null || stageJson.directory == '') stageJson.directory = 'week2';
				[
					mkBox('backdrop', -1500, -1000, 5500, 3500, '242336', 0, 0),
					mkAnim('bgTrees', 'erect/bgtrees', 200, 50, 'bgtrees', 1, 1, 0.8, 0.8),
					mkSpr('bgDark', 'erect/bgDark', -560, -220, 1, 1, 1, 1),
					{type: 'gf'},
					{type: 'dad'},
					{type: 'boyfriend'},
					mkSpr('stairsDark', 'erect/stairsDark', 966, -225, 1, 1, 1, 1)
				];

			case 'philly', 'phillyErect':
				if (stageJson.directory == null || stageJson.directory == '') stageJson.directory = 'week3';
				var pre = (stageName == 'phillyErect') ? 'philly/erect/' : 'philly/';
				[
					mkSpr('philly_sky', pre + 'sky', -100, 0, 1, 1, 0.1, 0.1),
					mkSpr('philly_city', pre + 'city', -255, 45, 0.9, 0.9, 0.3, 0.3),
					mkSpr('philly_behindTrain', pre + 'behindTrain', -299, 144, 1, 1, 1, 1),
					mkSpr('philly_street', pre + 'street', -299, 144, 1, 1, 1, 1),
					{type: 'gf'},
					{type: 'dad'},
					{type: 'boyfriend'}
				];

			case 'limo', 'limoErect':
				if (stageJson.directory == null || stageJson.directory == '') stageJson.directory = 'week4';
				var isE = (stageName == 'limoErect');
				var pre = isE ? 'limo/erect/' : 'limo/';
				[
					mkSpr('limoSunset', pre + 'limoSunset', -180, -80, isE ? 0.95 : 1.12, isE ? 0.95 : 1.05, 0.1, 0.1),
					mkAnim('bgLimo', pre + 'bgLimo', -200, 480, isE ? 'background limo blue' : 'background limo pink', 1, 1, 0.4, 0.4),
					{type: 'gf'},
					mkAnim('limoDrive', pre + 'limoDrive', -120, 550, 'Limo stage', 1, 1, 1, 1),
					{type: 'dad'},
					{type: 'boyfriend'}
				];

			case 'mall', 'mallErect':
				if (stageJson.directory == null || stageJson.directory == '') stageJson.directory = 'week5';
				var isE = (stageName == 'mallErect');
				var pre = isE ? 'christmas/erect/' : 'christmas/';
				[
					mkBox('domeBackdrop', -2500, -1500, 7000, 4000, isE ? '125B79' : '3C55CA', 0, 0),
					mkSpr('bgWalls', pre + 'bgWalls', isE ? -726 : -630, isE ? -566 : -492, isE ? 0.9 : 0.8, isE ? 0.9 : 0.8, 0.2, 0.2),
					mkAnim('upperBop', pre + 'upperBop', isE ? -374 : -396, -98, isE ? 'upperBop' : 'Upper Crowd Bob', 0.85, 0.85, 0.28, 0.28),
					mkSpr('bgEscalator', pre + 'bgEscalator', -1100, -540, 0.9, 0.9, 0.3, 0.3),
					mkSpr('christmasTree', pre + 'christmasTree', 370, -250, 1, 1, 0.4, 0.4),
					mkSpr('fgSnow', 'christmas/fgSnow', isE ? -1350 : -1150, 680, isE ? 1.1 : 1.0, 1, 1, 1),
					mkAnim('santa', 'christmas/santa', -840, 150, 'santa idle in fear', 1, 1, 1, 1),
					{type: 'gf'},
					{type: 'dad'},
					{type: 'boyfriend'}
				];

			case 'mallEvil':
				if (stageJson.directory == null || stageJson.directory == '') stageJson.directory = 'week5';
				[
					mkSpr('evilBG', 'christmas/evilBG', -400, -500, 0.8, 0.8, 0.2, 0.2),
					mkSpr('evilTree', 'christmas/evilTree', 300, -300, 1, 1, 0.2, 0.2),
					mkSpr('evilSnow', 'christmas/evilSnow', -200, 700, 1, 1, 1, 1),
					{type: 'gf'},
					{type: 'dad'},
					{type: 'boyfriend'}
				];

		case 'school', 'schoolErect':
				if (stageJson.directory == null || stageJson.directory == '') stageJson.directory = 'week6';
				var pre = (stageName == 'schoolErect') ? 'weeb/erect/' : 'weeb/';
				var schoolObjs:Array<Dynamic> = [
					mkSpr('weebSky', pre + 'weebSky', -626, -78, 6, 6, 0.2, 0.2, false, false),
					mkSpr('weebBackTrees', pre + 'weebBackTrees', -842, -80, 6, 6, 0.5, 0.5, false, false),
					mkSpr('weebSchool', pre + 'weebSchool', -816, -38, 6, 6, 0.75, 0.75, false, false),
					mkSpr('weebStreet', pre + 'weebStreet', -662, 6, 6, 6, 1, 1, false, false),
					mkSpr('weebTreesBack', pre + 'weebTreesBack', -500, 6, 6, 6, 1, 1, false, false),
					{
						type: 'animatedSprite',
						name: 'weebTrees',
						image: pre + 'weebTrees',
						x: -806,
						y: -1050,
						scale: [6, 6],
						scroll: [1, 1],
						alpha: 1,
						angle: 0,
						color: 'FFFFFF',
						flipX: false,
						flipY: false,
						antialiasing: false,
						filters: 3,
						firstAnimation: 'treeLoop',
						animations: [
							{anim: 'treeLoop', name: 'treeLoop', fps: 12, loop: true, indices: [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18], offsets: [0, 0]}
						]
					},
					mkAnim('petals', pre + 'petals', -20, -40, 'PETALS ALL', 6, 6, 0.85, 0.85, 24, false)
				];
				if (stageName != 'schoolErect')
					schoolObjs.push(mkAnim('bgGirls', 'weeb/bgFreaks', -646, 222, 'BG girls group', 6, 6, 1, 1, 24, false));
				schoolObjs.push({type: 'gf'});
				schoolObjs.push({type: 'dad'});
				schoolObjs.push({type: 'boyfriend'});
				schoolObjs;

			case 'schoolEvil':
				if (stageJson.directory == null || stageJson.directory == '') stageJson.directory = 'week6';
				[
					mkBox('solidBG', -1000, -1000, 4000, 3000, '1D0B1C', 0, 0),
					mkAnim('animatedEvilSchool', 'weeb/animatedEvilSchool', -300, -200, 'background 2', 6, 6, 0.8, 0.9, 24, false),
					{type: 'gf'},
					{type: 'dad'},
					{type: 'boyfriend'}
				];

			case 'tank':
				if (stageJson.directory == null || stageJson.directory == '') stageJson.directory = 'week7';
				[
					mkBox('solidSky', -2000, -1500, 6000, 4500, 'E3A26D', 0, 0),
					mkSpr('tankSky', 'tankSky', -650, -400, 1.5, 1.2, 0, 0),
					mkSpr('tankMountains', 'tankMountains', -380, -20, 1.3, 1.3, 0.2, 0.2),
					mkSpr('tankBuildings', 'tankBuildings', -260, 0, 1.15, 1.15, 0.3, 0.3),
					mkSpr('tankRuins', 'tankRuins', -200, 0, 1.1, 1.1, 0.35, 0.35),
					mkSpr('tankGround', 'tankGround', -420, -150, 1.15, 1.15, 1, 1),
					{type: 'gf'},
					{type: 'dad'},
					{type: 'boyfriend'}
				];

			case 'tankErect':
				if (stageJson.directory == null || stageJson.directory == '') stageJson.directory = 'week7';
				[
					mkBox('solidSky', -2000, -1500, 6000, 4500, 'E3A26D', 0, 0),
					mkSpr('erect_bg', 'erect/bg', -985, -805, 1.15, 1.15, 1, 1),
					{type: 'gf'},
					{type: 'dad'},
					{type: 'boyfriend'},
					mkSpr('erect_bricks', 'erect/bricksGround', 445, 774, 1.15, 1.15, 1, 1, true)
				];

			case 'phillyStreets', 'phillyStreetsErect':
				if (stageJson.directory == null || stageJson.directory == '') stageJson.directory = 'weekend1';
				var pre = (stageName == 'phillyStreetsErect') ? 'phillyStreets/erect/' : 'phillyStreets/';
				[
					mkBox('skySolid', -2000, -1500, 6000, 4000, '181629', 0, 0),
					mkSpr('phillySkybox', pre + 'phillySkybox', -650, -375, 0.65, 0.65, 0.1, 0.1),
					mkSpr('phillySkyline', pre + 'phillySkyline', -545, -273, 1, 1, 0.2, 0.2),
					mkSpr('phillyForegroundCity', pre + 'phillyForegroundCity', 625, 94, 1, 1, 0.3, 0.3),
					mkSpr('phillyHighway', pre + 'phillyHighway', 139, 209, 1, 1, 1, 1),
					mkSpr('phillyForeground', pre + 'phillyForeground', 88, 317, 1, 1, 1, 1),
					{type: 'gf'},
					{type: 'dad'},
					{type: 'boyfriend'}
				];

			default:
				null;
		};

		if (objs != null)
		{
			stageJson.objects = objs;
			return true;
		}
		return false;
	}
}
