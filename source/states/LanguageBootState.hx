package states;

import backend.ClientPrefs;
import backend.Language;
import backend.WidescreenUtil;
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

class LanguageBootState extends MusicBeatState
{
	public static var selectedThisSession:Bool = false;

	static final LANG_CODES:Array<String> = ['en-US', 'es-ES', 'pt-BR', 'ja-JP', 'zh-CN'];
	static final LANG_NAMES:Array<String> = ['English', 'Español', 'Português', '日本語', '简体中文'];
	static final LANG_COLORS:Array<Int> = [0xFF4B7BEC, 0xFFEA71FD, 0xFF38C172, 0xFFFF6B81, 0xFFF59E0B];
	static final LANG_HEADERS:Array<String> = [
		'SELECT LANGUAGE',
		'ELIGE TU IDIOMA',
		'ESCOLHA SEU IDIOMA',
		'言語を選択',
		'选择语言'
	];
	static final LANG_SUBS:Array<String> = [
		'You can change this anytime in Options',
		'Puedes cambiarlo después en Opciones',
		'Você pode mudar depois em Opções',
		'オプションからいつでも変更できます',
		'你可以随时在选项中更改'
	];
	static final LANG_HINTS_PC:Array<String> = [
		'UP / DOWN: Select   •   ENTER / CLICK: Confirm',
		'ARRIBA / ABAJO: Elegir   •   ENTER / CLIC: Confirmar',
		'CIMA / BAIXO: Escolher   •   ENTER / CLIQUE: Confirmar',
		'上下キー: 選択   •   ENTER / クリック: 決定',
		'上下键: 选择   •   ENTER / 点击: 确认'
	];
	static final LANG_HINTS_MOBILE:Array<String> = [
		'TAP A LANGUAGE TO CONTINUE',
		'TOCA UN IDIOMA PARA CONTINUAR',
		'TOQUE EM UM IDIOMA PARA CONTINUAR',
		'言語をタップして続行',
		'点击语言以继续'
	];

	var camUI:FlxCamera;
	var bg:FlxSprite;
	var topBar:FlxSprite;
	var bottomBar:FlxSprite;
	var colorTween:FlxTween;
	var headerTxt:FlxText;
	var subTxt:FlxText;
	var hintTxt:FlxText;
	var pointerLeft:Alphabet;
	var pointerRight:Alphabet;
	var langItems:Array<Alphabet> = [];
	var itemBounds:Array<{x:Float, y:Float, w:Float, h:Float}> = [];
	var curSelected:Int = 0;
	var confirming:Bool = false;
	var pointerBobTimer:Float = 0;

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

		var savedLang:String = (ClientPrefs.data != null && ClientPrefs.data.language != null) ? ClientPrefs.data.language : 'en-US';
		curSelected = LANG_CODES.indexOf(savedLang);
		if (curSelected < 0)
		{
			var low = savedLang.toLowerCase();
			if (low.indexOf('es') == 0) curSelected = 1;
			else if (low.indexOf('pt') == 0) curSelected = 2;
			else if (low.indexOf('ja') == 0) curSelected = 3;
			else if (low.indexOf('zh') == 0) curSelected = 4;
			else curSelected = 0;
		}

		bg = new FlxSprite().loadGraphic(Paths.image('menuDesat'));
		bg.antialiasing = ClientPrefs.data.antialiasing;
		bg.color = LANG_COLORS[curSelected];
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

		bottomBar = new FlxSprite(0, FlxG.height - 62).makeGraphic(1, 1, 0xA8000000);
		bottomBar.scale.set(FlxG.width, 62);
		bottomBar.updateHitbox();
		bottomBar.scrollFactor.set();
		bottomBar.cameras = [camUI];
		add(bottomBar);

		headerTxt = new FlxText(0, 26, FlxG.width, LANG_HEADERS[curSelected], 44);
		headerTxt.setFormat(Paths.font('vcr.ttf'), 44, FlxColor.WHITE, CENTER, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
		headerTxt.borderSize = 3;
		headerTxt.scrollFactor.set();
		headerTxt.cameras = [camUI];
		add(headerTxt);

		subTxt = new FlxText(0, 84, FlxG.width, LANG_SUBS[curSelected], 20);
		subTxt.setFormat(Paths.font('vcr.ttf'), 20, 0xFFE6EEFF, CENTER, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
		subTxt.borderSize = 1.75;
		subTxt.scrollFactor.set();
		subTxt.cameras = [camUI];
		add(subTxt);

		var rowSpacing:Float = 92;
		var firstY:Float = Math.floor(134 + (FlxG.height - 134 - 62 - (LANG_NAMES.length - 1) * rowSpacing - 72) * 0.5);

		for (i in 0...LANG_NAMES.length)
		{
			var item = new Alphabet(0, firstY + i * rowSpacing, LANG_NAMES[i], true);
			item.x = Math.floor((FlxG.width - item.width) * 0.5);
			item.scrollFactor.set();
			item.cameras = [camUI];
			add(item);
			langItems.push(item);

			var hitW = Math.max(480, item.width + 160);
			var hitH:Float = 82;
			itemBounds.push({
				x: (FlxG.width - hitW) * 0.5,
				y: item.y - 8,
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

		hintTxt = new FlxText(0, FlxG.height - 44, FlxG.width, '', 20);
		hintTxt.setFormat(Paths.font('vcr.ttf'), 20, FlxColor.WHITE, CENTER, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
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
		colorTween = FlxTween.color(bg, 0.35, bg.color, LANG_COLORS[curSelected], {ease: FlxEase.quadOut});

		var selCode:String = LANG_CODES[curSelected];
		headerTxt.text = LANG_HEADERS[curSelected];
		headerTxt.font = Paths.resolveUiFontForText(headerTxt.text, 'assets/fonts/vcr.ttf', selCode);
		subTxt.text = LANG_SUBS[curSelected];
		subTxt.font = Paths.resolveUiFontForText(subTxt.text, 'assets/fonts/vcr.ttf', selCode);
		hintTxt.text = #if mobile LANG_HINTS_MOBILE[curSelected] #else LANG_HINTS_PC[curSelected] #end;
		hintTxt.font = Paths.resolveUiFontForText(hintTxt.text, 'assets/fonts/vcr.ttf', selCode);

		for (i in 0...langItems.length)
		{
			var sel = (i == curSelected);
			langItems[i].alpha = sel ? 1.0 : 0.55;
		}
	}

	function positionPointers(bobX:Float)
	{
		var cur = langItems[curSelected];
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
		var next:Int = FlxMath.wrap(curSelected + delta, 0, LANG_CODES.length - 1);
		if (next != curSelected)
		{
			curSelected = next;
			refreshSelection(true);
		}
	}

	function confirmLanguage(idx:Int)
	{
		if (confirming) return;
		confirming = true;
		curSelected = idx;
		refreshSelection(false);
		positionPointers(0);

		ClientPrefs.data.language = LANG_CODES[curSelected];
		ClientPrefs.data.languagePromptSeenV273 = true;
		ClientPrefs.saveSettings();
		Language.reloadPhrases();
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
		for (i in 0...langItems.length)
		{
			if (i != curSelected)
				FlxTween.tween(langItems[i], {alpha: 0}, 0.25, {ease: FlxEase.quadOut});
		}

		var chosen = langItems[curSelected];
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
					confirmLanguage(hit);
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
				confirmLanguage(clicked);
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
			confirmLanguage(curSelected);
	}

	override public function onResize(Width:Int, Height:Int)
	{
		super.onResize(Width, Height);
		if (camUI != null) camUI.setSize(FlxG.width, FlxG.height);
		if (topBar != null) { topBar.scale.set(FlxG.width, 134); topBar.updateHitbox(); }
		if (bottomBar != null) { bottomBar.y = FlxG.height - 62; bottomBar.scale.set(FlxG.width, 62); bottomBar.updateHitbox(); }
		if (headerTxt != null) headerTxt.fieldWidth = FlxG.width;
		if (subTxt != null) subTxt.fieldWidth = FlxG.width;
		if (hintTxt != null) { hintTxt.y = FlxG.height - 42; hintTxt.fieldWidth = FlxG.width; }
		for (i in 0...langItems.length)
		{
			var item = langItems[i];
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
