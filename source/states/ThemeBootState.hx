package states;

import backend.ClientPrefs;
import backend.Language;
import backend.WidescreenUtil;
import backend.ui.SystemTheme;
import flixel.FlxCamera;
import flixel.FlxG;
import flixel.FlxSprite;
import flixel.effects.FlxFlicker;
import flixel.math.FlxMath;
import flixel.text.FlxText;
import flixel.tweens.FlxEase;
import flixel.tweens.FlxTween;
import flixel.util.FlxColor;
import flixel.util.FlxTimer;
import objects.Alphabet;

class ThemeBootState extends MusicBeatState
{
	public static var selectedThisSession:Bool = false;

	static final THEME_VALUES:Array<String> = ['Light', 'Dark', 'System'];
	static final THEME_COLORS:Array<Int> = [0xFF5FA8FF, 0xFF1D2230, 0xFF277AF7];

	var camUI:FlxCamera;
	var bg:FlxSprite;
	var colorTween:FlxTween;
	var headerTxt:FlxText;
	var subTxt:FlxText;
	var topBar:FlxSprite;
	var bottomBar:FlxSprite;
	var descTxt:FlxText;
	var hintTxt:FlxText;
	var pointerLeft:Alphabet;
	var pointerRight:Alphabet;
	var themeItems:Array<Alphabet> = [];
	var itemBounds:Array<{x:Float, y:Float, w:Float, h:Float}> = [];
	var themeDescs:Array<String> = [];
	var curSelected:Int = 2;
	var confirming:Bool = false;
	var pointerBobTimer:Float = 0;

	static function isLangPrefix(prefix:String):Bool
	{
		var lang:String = (ClientPrefs.data != null && ClientPrefs.data.language != null)
			? ClientPrefs.data.language.toLowerCase()
			: 'en-us';
		return lang.indexOf(prefix) == 0;
	}

	static function getLocalizedLabels():{header:String, sub:String, names:Array<String>, descs:Array<String>, hintPc:String, hintMob:String}
	{
		var osIsDark:Bool = SystemTheme.isOsDark(true);
		if (isLangPrefix('es'))
		{
			return {
				header: Language.getPhrase('theme_boot_header', 'ELIGE TU TEMA'),
				sub: Language.getPhrase('theme_boot_sub', 'Puedes cambiarlo después en Visuales'),
				names: ['Claro', 'Oscuro', 'Sistema'],
				descs: [
					'Tema claro para menús y modo online',
					'Tema oscuro para menús y modo online',
					'Usa el tema de tu dispositivo (' + (osIsDark ? 'Oscuro' : 'Claro') + ')'
				],
				hintPc: 'ARRIBA / ABAJO: Elegir   •   ENTER / CLIC: Confirmar',
				hintMob: 'TOCA UN TEMA PARA CONTINUAR'
			};
		}
		if (isLangPrefix('pt'))
		{
			return {
				header: Language.getPhrase('theme_boot_header', 'ESCOLHA O TEMA'),
				sub: Language.getPhrase('theme_boot_sub', 'Você pode mudar depois em Visuais'),
				names: ['Claro', 'Escuro', 'Sistema'],
				descs: [
					'Tema claro para menus e modo online',
					'Tema escuro para menus e modo online',
					'Segue o tema do dispositivo (' + (osIsDark ? 'Escuro' : 'Claro') + ')'
				],
				hintPc: 'CIMA / BAIXO: Escolher   •   ENTER / CLIQUE: Confirmar',
				hintMob: 'TOQUE EM UM TEMA PARA CONTINUAR'
			};
		}
		return {
			header: Language.getPhrase('theme_boot_header', 'SELECT UI THEME'),
			sub: Language.getPhrase('theme_boot_sub', 'You can change this anytime in Visuals Options'),
			names: ['Light', 'Dark', 'System'],
			descs: [
				'Bright Light theme for menus & Online UI',
				'Sleek Dark theme for menus & Online UI',
				'Automatically follows your device theme (' + (osIsDark ? 'Dark' : 'Light') + ')'
			],
			hintPc: 'UP / DOWN: Select   •   ENTER / CLICK: Confirm',
			hintMob: 'TAP A THEME TO CONTINUE'
		};
	}

	override function create()
	{
		super.create();

		#if mobile
		if (touchPad != null)
		{
			touchPad.visible = false;
			touchPad.active = false;
		}
		#else
		FlxG.mouse.visible = true;
		#end

		camUI = initPsychCamera();
		camUI.bgColor = FlxColor.BLACK;

		var savedTheme:String = (ClientPrefs.data != null && ClientPrefs.data.uiTheme != null)
			? ClientPrefs.data.uiTheme.trim().toLowerCase()
			: 'system';
		curSelected = switch (savedTheme)
		{
			case 'light': 0;
			case 'dark': 1;
			default: 2;
		};

		var loc = getLocalizedLabels();
		themeDescs = loc.descs;

		bg = new FlxSprite().loadGraphic(Paths.image('menuDesat'));
		bg.antialiasing = ClientPrefs.data.antialiasing;
		bg.color = THEME_COLORS[curSelected];
		bg.scrollFactor.set();
		bg.cameras = [camUI];
		WidescreenUtil.fitCoverBackground(bg);
		add(bg);

		topBar = new FlxSprite(0, 0).makeGraphic(1, 1, 0x99000000);
		topBar.scale.set(FlxG.width, 134);
		topBar.updateHitbox();
		topBar.scrollFactor.set();
		topBar.cameras = [camUI];
		add(topBar);

		bottomBar = new FlxSprite(0, FlxG.height - 96).makeGraphic(1, 1, 0xA8000000);
		bottomBar.scale.set(FlxG.width, 96);
		bottomBar.updateHitbox();
		bottomBar.scrollFactor.set();
		bottomBar.cameras = [camUI];
		add(bottomBar);

		headerTxt = new FlxText(0, 26, FlxG.width, loc.header, 44);
		headerTxt.setFormat(Paths.resolveUiFontForText(loc.header, 'assets/fonts/vcr.ttf'), 44, FlxColor.WHITE, CENTER, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
		headerTxt.borderSize = 3;
		headerTxt.scrollFactor.set();
		headerTxt.cameras = [camUI];
		add(headerTxt);

		subTxt = new FlxText(0, 84, FlxG.width, loc.sub, 20);
		subTxt.setFormat(Paths.resolveUiFontForText(loc.sub, 'assets/fonts/vcr.ttf'), 20, 0xFFE6EEFF, CENTER, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
		subTxt.borderSize = 1.75;
		subTxt.scrollFactor.set();
		subTxt.cameras = [camUI];
		add(subTxt);

		var rowSpacing:Float = 108;
		var firstY:Float = Math.floor(134 + (FlxG.height - 134 - 96 - (loc.names.length - 1) * rowSpacing - 72) * 0.5);

		for (i in 0...loc.names.length)
		{
			var item = new Alphabet(0, firstY + i * rowSpacing, loc.names[i], true);
			item.x = Math.floor((FlxG.width - item.width) * 0.5);
			item.scrollFactor.set();
			item.cameras = [camUI];
			add(item);
			themeItems.push(item);

			var hitW = Math.max(480, item.width + 160);
			var hitH:Float = 92;
			itemBounds.push({
				x: (FlxG.width - hitW) * 0.5,
				y: item.y - 10,
				w: hitW,
				h: hitH
			});
		}

		pointerLeft = new Alphabet(0, 0, '>', true);
		pointerLeft.scrollFactor.set();
		pointerLeft.cameras = [camUI];
		add(pointerLeft);

		pointerRight = new Alphabet(0, 0, '<', true);
		pointerRight.scrollFactor.set();
		pointerRight.cameras = [camUI];
		add(pointerRight);

		descTxt = new FlxText(0, FlxG.height - 84, FlxG.width, themeDescs[curSelected], 20);
		descTxt.setFormat(Paths.resolveUiFontForText(themeDescs[curSelected], 'assets/fonts/vcr.ttf'), 20, 0xFFE6EEFF, CENTER, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
		descTxt.borderSize = 1.5;
		descTxt.scrollFactor.set();
		descTxt.cameras = [camUI];
		add(descTxt);

		var hintStr:String = #if mobile loc.hintMob #else loc.hintPc #end;
		hintTxt = new FlxText(0, FlxG.height - 42, FlxG.width, hintStr, 18);
		hintTxt.setFormat(Paths.resolveUiFontForText(hintStr, 'assets/fonts/vcr.ttf'), 18, FlxColor.WHITE, CENTER, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
		hintTxt.borderSize = 1.5;
		hintTxt.scrollFactor.set();
		hintTxt.cameras = [camUI];
		add(hintTxt);

		refreshSelection(false);
		positionPointers(0);
	}

	function refreshSelection(playSound:Bool = true)
	{
		if (playSound)
			FlxG.sound.play(Paths.sound('scrollMenu'), 0.6);

		if (colorTween != null) colorTween.cancel();
		colorTween = FlxTween.color(bg, 0.35, bg.color, THEME_COLORS[curSelected], {ease: FlxEase.quadOut});

		if (descTxt != null && curSelected >= 0 && curSelected < themeDescs.length)
			descTxt.text = themeDescs[curSelected];

		for (i in 0...themeItems.length)
		{
			var sel = (i == curSelected);
			themeItems[i].alpha = sel ? 1.0 : 0.55;
		}
	}

	function positionPointers(bobX:Float)
	{
		var cur = themeItems[curSelected];
		if (cur == null) return;
		var py:Float = cur.y;
		pointerLeft.x = cur.x - pointerLeft.width - 30 - bobX;
		pointerLeft.y = py;
		pointerRight.x = cur.x + cur.width + 30 + bobX;
		pointerRight.y = py;
	}

	function changeSelection(delta:Int)
	{
		if (confirming) return;
		var next:Int = FlxMath.wrap(curSelected + delta, 0, THEME_VALUES.length - 1);
		if (next != curSelected)
		{
			curSelected = next;
			refreshSelection(true);
		}
	}

	function confirmTheme(idx:Int)
	{
		if (confirming) return;
		confirming = true;
		curSelected = idx;
		refreshSelection(false);
		positionPointers(0);

		ClientPrefs.data.uiTheme = THEME_VALUES[curSelected];
		ClientPrefs.data.themePromptSeenV451 = true;
		ClientPrefs.saveSettings();
		SystemTheme.sync(true);
		selectedThisSession = true;

		FlxG.sound.play(Paths.sound('confirmMenu'), 0.7);
		#if android
		mobile.MobileHaptic.vibrate(28, 170);
		#end
		#if !mobile
		FlxG.mouse.visible = false;
		#end

		pointerLeft.visible = false;
		pointerRight.visible = false;
		for (i in 0...themeItems.length)
		{
			if (i != curSelected)
				FlxTween.tween(themeItems[i], {alpha: 0}, 0.25, {ease: FlxEase.quadOut});
		}

		var chosen = themeItems[curSelected];
		if (chosen != null)
		{
			FlxFlicker.flicker(chosen, 0.55, 0.06, false, true, function(_)
			{
				FlxTransitionableState.skipNextTransIn = true;
				FlxTransitionableState.skipNextTransOut = true;
				MusicBeatState.switchState(new TitleState());
			});
		}
		else
		{
			new FlxTimer().start(0.35, function(_)
			{
				FlxTransitionableState.skipNextTransIn = true;
				FlxTransitionableState.skipNextTransOut = true;
				MusicBeatState.switchState(new TitleState());
			});
		}
	}

	function findItemAt(sx:Float, sy:Float):Int
	{
		for (i in 0...itemBounds.length)
		{
			var b = itemBounds[i];
			if (sx >= b.x && sx <= b.x + b.w && sy >= b.y && sy <= b.y + b.h)
				return i;
		}
		return -1;
	}

	override function update(elapsed:Float)
	{
		super.update(elapsed);

		pointerBobTimer += elapsed * 5.0;
		if (!confirming)
			positionPointers(Math.sin(pointerBobTimer) * 7.0);

		if (confirming) return;

		#if FLX_TOUCH
		for (touch in FlxG.touches.list)
		{
			if (touch != null && touch.justPressed)
			{
				var pt = touch.getScreenPosition(camUI);
				var hit = findItemAt(pt.x, pt.y);
				pt.put();
				if (hit >= 0)
				{
					confirmTheme(hit);
					return;
				}
			}
		}
		#end

		#if !mobile
		if (FlxG.mouse.justMoved)
		{
			var mpt = FlxG.mouse.getScreenPosition(camUI);
			var hover = findItemAt(mpt.x, mpt.y);
			mpt.put();
			if (hover >= 0 && hover != curSelected)
			{
				curSelected = hover;
				refreshSelection(true);
			}
		}
		if (FlxG.mouse.justPressed)
		{
			var cpt = FlxG.mouse.getScreenPosition(camUI);
			var clicked = findItemAt(cpt.x, cpt.y);
			cpt.put();
			if (clicked >= 0)
			{
				confirmTheme(clicked);
				return;
			}
		}
		if (FlxG.mouse.wheel != 0)
			changeSelection(FlxG.mouse.wheel > 0 ? -1 : 1);
		#end

		if (controls.UI_UP_P || controls.UI_LEFT_P)
			changeSelection(-1);
		else if (controls.UI_DOWN_P || controls.UI_RIGHT_P)
			changeSelection(1);
		else if (controls.ACCEPT)
			confirmTheme(curSelected);
	}

	override public function onResize(Width:Int, Height:Int)
	{
		super.onResize(Width, Height);
		if (camUI != null) camUI.setSize(FlxG.width, FlxG.height);
		if (topBar != null) { topBar.scale.set(FlxG.width, 134); topBar.updateHitbox(); }
		if (bottomBar != null) { bottomBar.y = FlxG.height - 96; bottomBar.scale.set(FlxG.width, 96); bottomBar.updateHitbox(); }
		if (headerTxt != null) headerTxt.fieldWidth = FlxG.width;
		if (subTxt != null) subTxt.fieldWidth = FlxG.width;
		if (descTxt != null) { descTxt.y = FlxG.height - 84; descTxt.fieldWidth = FlxG.width; }
		if (hintTxt != null) { hintTxt.y = FlxG.height - 42; hintTxt.fieldWidth = FlxG.width; }
		for (i in 0...themeItems.length)
		{
			var item = themeItems[i];
			if (item != null)
			{
				item.x = Math.floor((FlxG.width - item.width) * 0.5);
				if (i < itemBounds.length)
				{
					var hitW = Math.max(480, item.width + 160);
					itemBounds[i].x = (FlxG.width - hitW) * 0.5;
					itemBounds[i].w = hitW;
				}
			}
		}
	}
}
