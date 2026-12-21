package states.editors;

import flixel.graphics.FlxGraphic;

import flixel.system.debug.interaction.tools.Pointer.GraphicCursorCross;
import flixel.util.FlxDestroyUtil;

import openfl.net.FileReference;
import openfl.events.Event;
import openfl.events.IOErrorEvent;
import openfl.utils.Assets;
import openfl.display.BitmapData;
import openfl.display.Shape;

import objects.Character;
import objects.HealthIcon;
import objects.Bar;

import states.editors.content.Prompt;
import states.editors.content.PsychJsonPrinter;
import states.editors.content.FileDialogHandler;

class CharacterEditorState extends MusicBeatState implements PsychUIEventHandler.PsychUIEvent
{
	// HyperOS / MIUIX Dark Theme Palette (aligned with MiuixUI dark tokens)
	static inline final MIUIX_PRIMARY:Int = 0xFF277AF7;
	static inline final MIUIX_PRIMARY_HOVER:Int = 0xFF3E8BFF;
	static inline final MIUIX_PRIMARY_PRESS:Int = 0xFF1B64D6;
	static inline final MIUIX_SURFACE:Int = 0xFF101012;
	static inline final MIUIX_CARD:Int = 0xFF1A1A1E;
	static inline final MIUIX_CARD_HEADER:Int = 0xFF212126;
	static inline final MIUIX_CARD_HIGH:Int = 0xFF28282E;
	static inline final MIUIX_INPUT_BG:Int = 0xFF121216;
	static inline final MIUIX_SECONDARY_BTN:Int = 0xFF2E2E35;
	static inline final MIUIX_SECONDARY_HOVER:Int = 0xFF3D3D47;
	static inline final MIUIX_OUTLINE:Int = 0xFF33333C;
	static inline final MIUIX_TEXT:Int = 0xFFF5F5F7;
	static inline final MIUIX_TEXT_SUB:Int = 0xFF9A9AA6;
	static inline final MIUIX_SUCCESS:Int = 0xFF23A55A;
	static inline final MIUIX_SUCCESS_HOVER:Int = 0xFF2EC46E;
	static inline final MIUIX_DANGER:Int = 0xFFE5484D;
	static inline final MIUIX_DANGER_HOVER:Int = 0xFFF25E63;
	static inline final MIUIX_ACCENT_CYAN:Int = 0xFF5DAAFF;
	static inline final RIGHT_CARD_W:Int = 396;

	inline function uiFont(sample:String = 'A'):String
	{
		return Paths.resolveUiFontForText(sample);
	}

	var character:Character;
	var ghost:FlxSprite;
	var animateGhost:FlxAnimate;
	var animateGhostImage:String;
	var cameraFollowPointer:FlxSprite;
	var isAnimateSprite:Bool = false;

	var silhouettes:FlxSpriteGroup;
	var dadPosition = FlxPoint.weak();
	var bfPosition = FlxPoint.weak();

	var helpBg:FlxSprite;
	var helpTexts:FlxSpriteGroup;
	var cameraZoomText:FlxText;
	var frameAdvanceText:FlxText;

	var healthBar:Bar;
	var healthIcon:HealthIcon;

	var copiedOffset:Array<Float> = [0, 0];
	var _char:String = null;
	var _goToPlayState:Bool = true;
	var _forceIsPlayer:Null<Bool> = null;

	var anims = null;
	var animsTxt:FlxText;
	var curAnim = 0;

	private var camEditor:FlxCamera;
	private var camHUD:FlxCamera;

	var UI_box:PsychUIBox;
	var UI_characterbox:PsychUIBox;

	// Xiaomi MIUIX Draggable & Collapsible Cards
	var topBarBg:FlxSprite;
	var topBarTitle:FlxText;
	var btnToggleAllHUD:PsychUIButton;
	var btnResetUIPos:PsychUIButton;
	var btnToggleSilhouettes:PsychUIButton;
	var btnToggleHelp:PsychUIButton;
	var allHudCollapsed:Bool = false;

	// Card 1: Left Animation & Offsets Panel
	var animCardBg:FlxSprite;
	var animCardHeader:FlxSprite;
	var animCardTitle:FlxText;
	var animCardHint:FlxText;
	var btnCollapseAnimCard:PsychUIButton;
	var animCardCollapsed:Bool = false;
	var animCardX:Float = 16;
	var animCardY:Float = 56;
	var draggingAnimCard:Bool = false;
	var dragAnimOffset:FlxPoint = FlxPoint.get();

	// Card 2: Settings / Ghost Panel (UI_box wrapper)
	var settingsCardBg:FlxSprite;
	var settingsCardHeader:FlxSprite;
	var settingsCardTitle:FlxText;
	var btnCollapseSettingsCard:PsychUIButton;
	var settingsCardCollapsed:Bool = false;
	var draggingSettingsCard:Bool = false;
	var dragSettingsOffset:FlxPoint = FlxPoint.get();
	var lastSettingsBoxPos:FlxPoint = FlxPoint.get();

	// Card 3: Character / Animations Inspector (UI_characterbox wrapper)
	var charCardBg:FlxSprite;
	var charCardHeader:FlxSprite;
	var charCardTitle:FlxText;
	var btnCollapseCharCard:PsychUIButton;
	var charCardCollapsed:Bool = false;
	var draggingCharCard:Bool = false;
	var dragCharOffset:FlxPoint = FlxPoint.get();
	var lastCharBoxPos:FlxPoint = FlxPoint.get();

	var healthCardBg:FlxSprite;
	var healthCardHeader:FlxSprite;
	var healthCardLabel:FlxText;
	var btnCollapseHealthCard:PsychUIButton;
	var healthCardCollapsed:Bool = false;
	var draggingHealthCard:Bool = false;
	var dragHealthOffset:FlxPoint = FlxPoint.get();
	var healthCardX:Float = 16;
	var healthCardY:Float = 555;

	// Double-click detection for collapsing/expanding panels or full HUD
	var lastClickTimer:Float = 999;
	var lastClickX:Float = -999;
	var lastClickY:Float = -999;

	var unsavedProgress:Bool = false;

	#if mobile
	var mobileCamMode:Bool = false;
	var mobileShiftMode:Bool = false;
	var mobileBtnMode:PsychUIButton;
	var mobileBtnShift:PsychUIButton;
	var mobileBtnZoomIn:PsychUIButton;
	var mobileBtnZoomOut:PsychUIButton;
	var mobileBtnLeft:PsychUIButton;
	var mobileBtnDown:PsychUIButton;
	var mobileBtnUp:PsychUIButton;
	var mobileBtnRight:PsychUIButton;
	var mobileBtnFrmPrev:PsychUIButton;
	var mobileBtnFrmNext:PsychUIButton;
	var mobileDirHeld:Array<Bool> = [false, false, false, false]; // L, R, U, D
	var mobileDirPrev:Array<Bool> = [false, false, false, false];
	var mobileFrmHeld:Array<Bool> = [false, false]; // A, D
	var mobileFrmPrev:Array<Bool> = [false, false];
	var mobileAnimDelta:Int = 0;
	var mobileReplayPressed:Bool = false;
	var mobileResetOffsetPressed:Bool = false;
	var mobileUndoOffsetPressed:Bool = false;
	#end

	var selectedFormat:FlxTextFormat = new FlxTextFormat(0xFF5DAAFF, true);

	inline function isPortuguese():Bool
	{
		var lang:String = (ClientPrefs.data != null && ClientPrefs.data.language != null) ? ClientPrefs.data.language.toLowerCase() : 'en-us';
		return lang.startsWith('pt');
	}

	inline function tr(key:String, enText:String, ptText:String):String
	{
		var fallback:String = isPortuguese() ? ptText : enText;
		#if TRANSLATIONS_ALLOWED
		return Language.getPhrase(key, fallback);
		#else
		return fallback;
		#end
	}

	inline function isPointInRect(px:Float, py:Float, rx:Float, ry:Float, rw:Float, rh:Float):Bool
	{
		return px >= rx && px <= rx + rw && py >= ry && py <= ry + rh;
	}

	public function new(char:String = null, goToPlayState:Bool = true, forceIsPlayer:Null<Bool> = null)
	{
		this._char = char;
		this._goToPlayState = goToPlayState;
		this._forceIsPlayer = forceIsPlayer;
		if(this._char == null) this._char = Character.DEFAULT_CHARACTER;

		super();
	}

	override function create()
	{
		if (!_goToPlayState)
		{
			Paths.clearStoredMemory();
			Paths.clearUnusedMemory();
		}

		if (Main.fpsVar != null)
			Main.fpsVar.visible = false;

		FlxG.sound.music.stop();
		camEditor = initPsychCamera();

		camHUD = new FlxCamera();
		camHUD.bgColor.alpha = 0;
		FlxG.cameras.add(camHUD, false);

		loadBG();

		silhouettes = new FlxSpriteGroup();
		add(silhouettes);

		var dad = new FlxSprite(dadPosition.x, dadPosition.y).loadGraphic(Paths.image('editors/silhouetteDad'));
		dad.antialiasing = ClientPrefs.data.antialiasing;
		dad.active = false;
		dad.offset.set(-4, 1);
		silhouettes.add(dad);

		var boyfriend = new FlxSprite(bfPosition.x, bfPosition.y + 350).loadGraphic(Paths.image('editors/silhouetteBF'));
		boyfriend.antialiasing = ClientPrefs.data.antialiasing;
		boyfriend.active = false;
		boyfriend.offset.set(-6, 2);
		silhouettes.add(boyfriend);

		silhouettes.alpha = 0.25;

		ghost = new FlxSprite();
		ghost.visible = false;
		ghost.alpha = ghostAlpha;
		add(ghost);

		// Card 1: HyperOS / MIUIX Left Animation & Offsets Card (Draggable + Collapsible)
		animCardBg = new FlxSprite(animCardX, animCardY + 30);
		animCardBg.loadGraphic(makeMiuixCardGraphic(285, 360, MIUIX_CARD, 16, MIUIX_OUTLINE, 1.0, 0.94));
		animCardBg.antialiasing = true;
		animCardBg.scrollFactor.set();
		animCardBg.cameras = [camHUD];
		add(animCardBg);

		animCardHeader = new FlxSprite(animCardX, animCardY);
		animCardHeader.loadGraphic(makeMiuixHeaderGraphic(285, 32, MIUIX_CARD_HEADER, MIUIX_PRIMARY, 14, MIUIX_OUTLINE));
		animCardHeader.antialiasing = true;
		animCardHeader.scrollFactor.set();
		animCardHeader.cameras = [camHUD];
		add(animCardHeader);

		var animTitleStr:String = tr('charedit_anims_offsets', 'ANIMATIONS & OFFSETS', 'ANIMAÇÕES & OFFSETS');
		animCardTitle = new FlxText(animCardX + 16, animCardY + 8, 228, animTitleStr);
		animCardTitle.setFormat(uiFont(animTitleStr), 12, MIUIX_TEXT, LEFT);
		animCardTitle.bold = true;
		animCardTitle.antialiasing = true;
		animCardTitle.scrollFactor.set();
		animCardTitle.cameras = [camHUD];
		add(animCardTitle);

		animsTxt = new FlxText(animCardX + 14, animCardY + 40, 258, '');
		animsTxt.setFormat(uiFont(), 13, MIUIX_TEXT, LEFT);
		animsTxt.antialiasing = true;
		animsTxt.scrollFactor.set();
		animsTxt.cameras = [camHUD];

		var animHintStr:String = tr('charedit_anim_hint', 'W/S: Switch • Arrows / R-Click: Offset', 'W/S: Trocar • Setas / Clique Dir: Offset');
		animCardHint = new FlxText(animCardX + 12, animCardY + 365, 260, animHintStr);
		animCardHint.setFormat(uiFont(animHintStr), 11, MIUIX_TEXT_SUB, CENTER);
		animCardHint.antialiasing = true;
		animCardHint.scrollFactor.set();
		animCardHint.cameras = [camHUD];
		add(animCardHint);

		btnCollapseAnimCard = new PsychUIButton(animCardX + 252, animCardY + 5, "-", function() {
			toggleAnimCardCollapse();
		}, 24, 22);
		styleMiuixButton(btnCollapseAnimCard, MIUIX_SECONDARY_BTN, MIUIX_PRIMARY, 8);
		btnCollapseAnimCard.scrollFactor.set();
		btnCollapseAnimCard.cameras = [camHUD];
		add(btnCollapseAnimCard);

		addCharacter();

		cameraFollowPointer = new FlxSprite().loadGraphic(FlxGraphic.fromClass(GraphicCursorCross));
		cameraFollowPointer.setGraphicSize(40, 40);
		cameraFollowPointer.updateHitbox();
		add(cameraFollowPointer);

		// Bottom-Left Health Preview Card
		healthCardX = 16;
		healthCardY = FlxG.height - 165;

		healthCardBg = new FlxSprite(healthCardX, healthCardY + 30);
		healthCardBg.loadGraphic(makeMiuixCardGraphic(640, 120, MIUIX_CARD, 16, MIUIX_OUTLINE, 1.0, 0.92));
		healthCardBg.antialiasing = true;
		healthCardBg.scrollFactor.set();
		healthCardBg.cameras = [camHUD];
		add(healthCardBg);

		healthCardHeader = new FlxSprite(healthCardX, healthCardY);
		healthCardHeader.loadGraphic(makeMiuixHeaderGraphic(640, 30, MIUIX_CARD_HEADER, MIUIX_ACCENT_CYAN, 13, MIUIX_OUTLINE));
		healthCardHeader.antialiasing = true;
		healthCardHeader.scrollFactor.set();
		healthCardHeader.cameras = [camHUD];
		add(healthCardHeader);

		var healthTitleStr:String = tr('charedit_health_preview', 'HEALTH BAR & ICON PREVIEW', 'PRÉVIA DA BARRA DE VIDA & ÍCONE');
		healthCardLabel = new FlxText(healthCardX + 16, healthCardY + 7, 360, healthTitleStr);
		healthCardLabel.setFormat(uiFont(healthTitleStr), 12, MIUIX_TEXT, LEFT);
		healthCardLabel.bold = true;
		healthCardLabel.antialiasing = true;
		healthCardLabel.scrollFactor.set();
		healthCardLabel.cameras = [camHUD];
		add(healthCardLabel);

		btnCollapseHealthCard = new PsychUIButton(healthCardX + 606, healthCardY + 5, "-", function() {
			toggleHealthCardCollapse();
		}, 24, 20);
		styleMiuixButton(btnCollapseHealthCard, MIUIX_SECONDARY_BTN, MIUIX_PRIMARY, 8);
		btnCollapseHealthCard.scrollFactor.set();
		btnCollapseHealthCard.cameras = [camHUD];

		healthBar = new Bar(healthCardX + 20, healthCardY + 97);
		healthBar.scrollFactor.set();
		healthBar.cameras = [camHUD];

		healthIcon = new HealthIcon(character.healthIcon, false, false);
		healthIcon.setPosition(healthCardX - 16, healthCardY + 23);
		healthIcon.cameras = [camHUD];

		add(healthBar);
		add(healthIcon);
		add(btnCollapseHealthCard);
		add(animsTxt);

		// Top Floating Control & Status Bar
		var barW:Int = FlxG.width - 32;
		topBarBg = new FlxSprite(16, 10);
		topBarBg.loadGraphic(makeMiuixCardGraphic(barW, 38, MIUIX_CARD_HEADER, 14, MIUIX_OUTLINE, 1.0, 0.96));
		topBarBg.antialiasing = true;
		topBarBg.scrollFactor.set();
		topBarBg.cameras = [camHUD];
		add(topBarBg);

		var topTitleStr = tr('charedit_title', 'CHARACTER EDITOR', 'EDITOR DE PERSONAGEM') + '  •  ' + _char;
		topBarTitle = new FlxText(30, 19, 290, topTitleStr);
		topBarTitle.setFormat(uiFont(topTitleStr), 13, MIUIX_TEXT, LEFT);
		topBarTitle.bold = true;
		topBarTitle.antialiasing = true;
		topBarTitle.scrollFactor.set();
		topBarTitle.cameras = [camHUD];
		add(topBarTitle);

		cameraZoomText = new FlxText(320, 20, 150, 'Zoom: 1x');
		cameraZoomText.setFormat(uiFont(), 12, MIUIX_TEXT_SUB, CENTER);
		cameraZoomText.bold = true;
		cameraZoomText.antialiasing = true;
		cameraZoomText.scrollFactor.set();
		cameraZoomText.cameras = [camHUD];
		add(cameraZoomText);

		frameAdvanceText = new FlxText(470, 20, 240, '');
		frameAdvanceText.setFormat(uiFont(), 12, MIUIX_ACCENT_CYAN, CENTER);
		frameAdvanceText.bold = true;
		frameAdvanceText.antialiasing = true;
		frameAdvanceText.scrollFactor.set();
		frameAdvanceText.cameras = [camHUD];
		add(frameAdvanceText);

		btnToggleAllHUD = new PsychUIButton(FlxG.width - 525, 16, tr('charedit_hide_ui', 'Hide UI (TAB)', 'Ocultar UI (TAB)'), function() {
			toggleAllHudCollapse();
		}, 175, 26);
		styleMiuixButton(btnToggleAllHUD, MIUIX_PRIMARY, MIUIX_PRIMARY_HOVER, 10);
		btnToggleAllHUD.scrollFactor.set();
		btnToggleAllHUD.cameras = [camHUD];
		add(btnToggleAllHUD);

		btnResetUIPos = new PsychUIButton(FlxG.width - 342, 16, tr('charedit_reset_pos', 'Reset UI Pos', 'Resetar Pos UI'), function() {
			resetAllCardPositions();
		}, 105, 26);
		styleMiuixButton(btnResetUIPos, MIUIX_SECONDARY_BTN, MIUIX_SECONDARY_HOVER, 10);
		btnResetUIPos.scrollFactor.set();
		btnResetUIPos.cameras = [camHUD];
		add(btnResetUIPos);

		btnToggleSilhouettes = new PsychUIButton(FlxG.width - 229, 16, tr('charedit_silhouettes', 'Silhouettes (F12)', 'Silhuetas (F12)'), function() {
			silhouettes.visible = !silhouettes.visible;
		}, 110, 26);
		styleMiuixButton(btnToggleSilhouettes, MIUIX_SECONDARY_BTN, MIUIX_SECONDARY_HOVER, 10);
		btnToggleSilhouettes.scrollFactor.set();
		btnToggleSilhouettes.cameras = [camHUD];
		add(btnToggleSilhouettes);

		btnToggleHelp = new PsychUIButton(FlxG.width - 111, 16, tr('charedit_help', 'Help (F1)', 'Ajuda (F1)'), function() {
			helpBg.visible = !helpBg.visible;
			helpTexts.visible = helpBg.visible;
		}, 85, 26);
		styleMiuixButton(btnToggleHelp, MIUIX_SECONDARY_BTN, MIUIX_PRIMARY, 10);
		btnToggleHelp.scrollFactor.set();
		btnToggleHelp.cameras = [camHUD];
		add(btnToggleHelp);

		FlxG.mouse.visible = true;
		FlxG.camera.zoom = 1;

		makeUIMenu();
		addHelpScreen();

		updatePointerPos();
		updateHealthBar();
		character.finishAnimation();

		if(!_goToPlayState && ClientPrefs.data.cacheOnGPU) Paths.clearUnusedMemory();

		super.create();
	}

	override function destroy()
	{
		if (Main.fpsVar != null)
			Main.fpsVar.visible = ClientPrefs.data.showFPS;
		dragAnimOffset.put();
		dragSettingsOffset.put();
		dragCharOffset.put();
		dragHealthOffset.put();
		lastSettingsBoxPos.put();
		lastCharBoxPos.put();
		super.destroy();
	}

	function makeMiuixCardGraphic(w:Int, h:Int, fillColor:Int, radius:Float = 16, borderColor:Int = 0xFF33333C, borderSize:Float = 1.0, fillAlpha:Float = 0.94):FlxGraphic
	{
		var key = 'miuix_v2_card_${w}_${h}_${fillColor}_${radius}_${borderColor}_${borderSize}_${fillAlpha}';
		var existing:FlxGraphic = FlxG.bitmap.get(key);
		if (existing != null) return existing;

		var bmp = new BitmapData(w, h, true, 0x00000000);
		var shape = new Shape();
		var pad:Float = borderSize > 0 ? (borderSize * 0.5) : 0.0;
		if (borderSize > 0)
			shape.graphics.lineStyle(borderSize, borderColor & 0xFFFFFF, 0.72, true);
		shape.graphics.beginFill(fillColor & 0xFFFFFF, fillAlpha);
		backend.ui.MiuixUI.drawSquircleRect(shape.graphics, pad, pad, w - borderSize, h - borderSize, radius);
		shape.graphics.endFill();

		// Subtle HyperOS top inner sheen
		if (radius > 0 && h >= 28)
		{
			shape.graphics.lineStyle(0, 0, 0);
			shape.graphics.beginFill(0xFFFFFF, 0.045);
			backend.ui.MiuixUI.drawSquircleRect(shape.graphics, pad + 1, pad + 1, Math.max(1, w - borderSize - 2), Math.min(20, h * 0.25), Math.max(2, radius - 1));
			shape.graphics.endFill();
		}
		bmp.draw(shape);

		return FlxG.bitmap.add(bmp, false, key);
	}

	function makeMiuixHeaderGraphic(w:Int, h:Int, fillColor:Int, accentColor:Int, radius:Float = 13, borderColor:Int = 0xFF33333C):FlxGraphic
	{
		var key = 'miuix_v2_hdr_${w}_${h}_${fillColor}_${accentColor}_${radius}_${borderColor}';
		var existing:FlxGraphic = FlxG.bitmap.get(key);
		if (existing != null) return existing;

		var bmp = new BitmapData(w, h, true, 0x00000000);
		var shape = new Shape();
		shape.graphics.lineStyle(1.0, borderColor & 0xFFFFFF, 0.78, true);
		shape.graphics.beginFill(fillColor & 0xFFFFFF, 0.97);
		backend.ui.MiuixUI.drawSquircleRect(shape.graphics, 0.5, 0.5, w - 1.0, h - 1.0, radius);
		shape.graphics.endFill();

		shape.graphics.lineStyle(0, 0, 0);
		shape.graphics.beginFill(accentColor & 0xFFFFFF, 0.95);
		backend.ui.MiuixUI.drawSquircleRect(shape.graphics, 7, 8, 3.5, h - 16, 2);
		shape.graphics.endFill();

		// Minimalist center drag grabber
		shape.graphics.beginFill(0xFFFFFF, 0.18);
		backend.ui.MiuixUI.drawSquircleRect(shape.graphics, (w * 0.5) - 16, 4, 32, 3, 1.5);
		shape.graphics.endFill();

		bmp.draw(shape);
		return FlxG.bitmap.add(bmp, false, key);
	}

	function makeMiuixTabGraphic(w:Int, h:Int, radius:Float = 9):FlxGraphic
	{
		var key = 'miuix_v2_tab_${w}_${h}_${radius}';
		var existing:FlxGraphic = FlxG.bitmap.get(key);
		if (existing != null) return existing;

		var bmp = new BitmapData(w, h, true, 0x00000000);
		var shape = new Shape();
		var padX:Float = 4;
		var padY:Float = 3;
		shape.graphics.lineStyle(1, 0xFFFFFF, 0.08, true);
		shape.graphics.beginFill(0xFFFFFF, 1.0);
		backend.ui.MiuixUI.drawSquircleRect(shape.graphics, padX, padY, Math.max(4, w - padX * 2), Math.max(4, h - padY * 2), radius);
		shape.graphics.endFill();
		bmp.draw(shape);
		return FlxG.bitmap.add(bmp, false, key);
	}

	function makeMiuixCheckBoxGraphic():FlxGraphic
	{
		var key = 'miuix_v2_checkbox_18';
		var existing:FlxGraphic = FlxG.bitmap.get(key);
		if (existing != null) return existing;

		var sz = 18;
		var bmp = new BitmapData(sz * 2, sz, true, 0x00000000);
		var shape = new Shape();

		// Frame 0: Unchecked recessed dark squircle
		shape.graphics.lineStyle(1.4, MIUIX_OUTLINE & 0xFFFFFF, 1.0, true);
		shape.graphics.beginFill(MIUIX_INPUT_BG & 0xFFFFFF, 1.0);
		backend.ui.MiuixUI.drawSquircleRect(shape.graphics, 1, 1, sz - 2, sz - 2, 5.5);
		shape.graphics.endFill();

		// frame 1: checked HyperOS blue squircle + white checkmark
		shape.graphics.lineStyle(0, 0, 0);
		shape.graphics.beginFill(MIUIX_PRIMARY & 0xFFFFFF, 1.0);
		backend.ui.MiuixUI.drawSquircleRect(shape.graphics, sz + 1, 1, sz - 2, sz - 2, 5.5);
		shape.graphics.endFill();

		shape.graphics.lineStyle(2.2, 0xFFFFFF, 1.0, true, openfl.display.LineScaleMode.NORMAL, openfl.display.CapsStyle.ROUND, openfl.display.JointStyle.ROUND);
		shape.graphics.moveTo(sz + 4.8, 9.2);
		shape.graphics.lineTo(sz + 7.7, 12.4);
		shape.graphics.lineTo(sz + 13.4, 5.8);

		bmp.draw(shape);
		return FlxG.bitmap.add(bmp, false, key);
	}

	function makeMiuixGlyphButtonGraphic(glyph:String, w:Int = 16, h:Int = 20):FlxGraphic
	{
		var key = 'miuix_v2_glyph_${glyph}_${w}_${h}';
		var existing:FlxGraphic = FlxG.bitmap.get(key);
		if (existing != null) return existing;

		var bmp = new BitmapData(w * 2, h, true, 0x00000000);
		var shape = new Shape();
		for (state in 0...2)
		{
			var ox:Float = state * w;
			var fill:Int = (state == 0) ? MIUIX_SECONDARY_BTN : MIUIX_PRIMARY;
			var bCol:Int = (state == 0) ? MIUIX_OUTLINE : MIUIX_PRIMARY_HOVER;
			shape.graphics.lineStyle(1, bCol & 0xFFFFFF, 0.85, true);
			shape.graphics.beginFill(fill & 0xFFFFFF, 1.0);
			backend.ui.MiuixUI.drawSquircleRect(shape.graphics, ox + 0.5, 0.5, w - 1, h - 1, 5.0);
			shape.graphics.endFill();

			var cx = ox + w * 0.5;
			var cy = h * 0.5;
			shape.graphics.lineStyle(1.7, 0xFFFFFF, 0.96, true, openfl.display.LineScaleMode.NORMAL, openfl.display.CapsStyle.ROUND, openfl.display.JointStyle.ROUND);
			if (glyph == '+')
			{
				shape.graphics.moveTo(cx - 3.2, cy);
				shape.graphics.lineTo(cx + 3.2, cy);
				shape.graphics.moveTo(cx, cy - 3.2);
				shape.graphics.lineTo(cx, cy + 3.2);
			}
			else if (glyph == '-')
			{
				shape.graphics.moveTo(cx - 3.2, cy);
				shape.graphics.lineTo(cx + 3.2, cy);
			}
			else if (glyph == 'v')
			{
				shape.graphics.moveTo(cx - 3.6, cy - 1.5);
				shape.graphics.lineTo(cx, cy + 2.3);
				shape.graphics.lineTo(cx + 3.6, cy - 1.5);
			}
		}
		bmp.draw(shape);
		return FlxG.bitmap.add(bmp, false, key);
	}

	function styleMiuixButton(btn:PsychUIButton, normalHex:Int, hoverHex:Int, radius:Float = 9, textColorHex:Int = 0xFFFFFFFF)
	{
		if (btn == null) return;
		var w = Std.int(btn.bg.width);
		var h = Std.int(btn.bg.height);
		if (w <= 1) w = 80;
		if (h <= 1) h = 24;

		var key = 'miuix_v2_btn_${w}_${h}_${radius}';
		var graphic:FlxGraphic = FlxG.bitmap.get(key);
		if (graphic == null)
		{
			var bmp = new BitmapData(w, h, true, 0x00000000);
			var shape = new Shape();
			shape.graphics.lineStyle(1, 0xFFFFFF, 0.12, true);
			shape.graphics.beginFill(0xFFFFFF, 1.0);
			backend.ui.MiuixUI.drawSquircleRect(shape.graphics, 0.5, 0.5, w - 1, h - 1, radius);
			shape.graphics.endFill();
			bmp.draw(shape);
			graphic = FlxG.bitmap.add(bmp, false, key);
		}
		btn.bg.loadGraphic(graphic);
		btn.bg.scale.set(1, 1);
		btn.bg.updateHitbox();
		btn.bg.antialiasing = true;

		btn.normalStyle.bgColor = normalHex;
		btn.normalStyle.textColor = textColorHex;
		btn.normalStyle.bgAlpha = 0.98;

		btn.hoverStyle.bgColor = hoverHex;
		btn.hoverStyle.textColor = 0xFFFFFFFF;
		btn.hoverStyle.bgAlpha = 1.0;

		btn.clickStyle.bgColor = MIUIX_PRIMARY_PRESS;
		btn.clickStyle.textColor = 0xFFFFFFFF;
		btn.clickStyle.bgAlpha = 1.0;

		btn.text.setFormat(uiFont(btn.text.text), 11, textColorHex, CENTER);
		btn.text.bold = true;
		btn.text.antialiasing = true;
		btn.text.fieldWidth = w;
		btn.text.x = btn.bg.x;
		btn.text.y = btn.bg.y + (h - btn.text.height) * 0.5;
		btn.forceCheckNext = true;
	}

	function styleMiuixInput(input:PsychUIInputText)
	{
		if (input == null) return;
		var isDD = Std.isOfType(input, PsychUIDropDownMenu);
		var w = Std.int(Math.max(24, Math.round(input.bg.width)));
		var h:Int = isDD ? 20 : Std.int(Math.max(20, Math.round(input.bg.height)));
		var gfx:FlxGraphic = makeMiuixCardGraphic(w, h, MIUIX_INPUT_BG, 6, MIUIX_OUTLINE, 1.0, 0.98);
		input.bg.loadGraphic(gfx);
		input.bg.scale.set(1, 1);
		input.bg.updateHitbox();
		input.bg.color = FlxColor.WHITE;
		input.bg.antialiasing = true;
		input.behindText.alpha = 0.0;
		input.behindText.x = input.bg.x + 1;
		input.behindText.y = input.bg.y + 1;
		input.behindText.setGraphicSize(Math.max(1, w - 2), Math.max(1, h - 2));
		input.behindText.updateHitbox();
		input.fieldWidth = w;
		input.textObj.setFormat(uiFont(), 11, MIUIX_TEXT, LEFT);
		input.textObj.fieldWidth = Math.max(1, w - 6);
		input.textObj.antialiasing = true;
		input.textObj.x = input.bg.x + 3;
		input.textObj.y = input.bg.y + Math.max(1, (h - input.textObj.height) * 0.5);
		input.caret.color = MIUIX_ACCENT_CYAN;
		input.selection.color = MIUIX_PRIMARY;
	}

	function styleMiuixStepper(stepper:PsychUINumericStepper)
	{
		if (stepper == null) return;
		styleMiuixInput(stepper);
		var btnW = 16;
		var btnH = Std.int(Math.max(18, Math.round(stepper.bg.height)));
		if (stepper.buttonPlus != null)
		{
			stepper.buttonPlus.loadGraphic(makeMiuixGlyphButtonGraphic('+', btnW, btnH), true, btnW, btnH);
			stepper.buttonPlus.animation.add('normal', [0], false);
			stepper.buttonPlus.animation.add('pressed', [1], false);
			stepper.buttonPlus.animation.play('normal');
			stepper.buttonPlus.color = FlxColor.WHITE;
			stepper.buttonPlus.antialiasing = true;
			stepper.buttonPlus.x = stepper.bg.x + stepper.bg.width + 1;
			stepper.buttonPlus.y = stepper.bg.y;
		}
		if (stepper.buttonMinus != null)
		{
			stepper.buttonMinus.loadGraphic(makeMiuixGlyphButtonGraphic('-', btnW, btnH), true, btnW, btnH);
			stepper.buttonMinus.animation.add('normal', [0], false);
			stepper.buttonMinus.animation.add('pressed', [1], false);
			stepper.buttonMinus.animation.play('normal');
			stepper.buttonMinus.color = FlxColor.WHITE;
			stepper.buttonMinus.antialiasing = true;
			stepper.buttonMinus.x = stepper.bg.x + stepper.bg.width + btnW + 2;
			stepper.buttonMinus.y = stepper.bg.y;
		}
	}

	function styleMiuixDropDown(dd:PsychUIDropDownMenu)
	{
		if (dd == null) return;
		styleMiuixInput(dd);
		if (dd.button != null)
		{
			var btnSz = 20;
			dd.button.loadGraphic(makeMiuixGlyphButtonGraphic('v', btnSz, btnSz), true, btnSz, btnSz);
			dd.button.scale.set(1, 1);
			dd.button.updateHitbox();
			dd.button.animation.add('normal', [0], false);
			dd.button.animation.add('pressed', [1], false);
			dd.button.animation.play('normal', true);
			dd.button.color = FlxColor.WHITE;
			dd.button.antialiasing = true;
			dd.button.x = dd.bg.x + dd.bg.width + 2;
			dd.button.y = dd.bg.y;
		}
		@:privateAccess
		{
			if (dd._scrollTrack != null) dd._scrollTrack.color = MIUIX_INPUT_BG;
			if (dd._scrollThumb != null) dd._scrollThumb.color = MIUIX_PRIMARY;
			if (dd._items != null)
			{
				for (item in dd._items)
				{
					if (item == null) continue;
					item.normalStyle.bgColor = MIUIX_CARD_HIGH;
					item.normalStyle.textColor = MIUIX_TEXT;
					item.normalStyle.bgAlpha = 0.99;
					item.hoverStyle.bgColor = MIUIX_PRIMARY;
					item.hoverStyle.textColor = 0xFFFFFFFF;
					item.hoverStyle.bgAlpha = 1.0;
					if (item.text != null)
					{
						item.text.setFormat(uiFont(item.text.text), 11, MIUIX_TEXT, LEFT);
						item.text.fieldWidth = Math.max(1, item.bg.width - 8);
						item.text.antialiasing = true;
					}
					item.forceNextUpdate = true;
				}
			}
		}
	}

	function styleMiuixCheckBox(cb:PsychUICheckBox)
	{
		if (cb == null) return;
		var curChecked:Bool = cb.checked;
		cb.box.loadGraphic(makeMiuixCheckBoxGraphic(), true, 18, 18);
		cb.box.animation.add('false', [0]);
		cb.box.animation.add('true', [1]);
		cb.box.animation.play(Std.string(curChecked));
		cb.box.color = FlxColor.WHITE;
		cb.box.antialiasing = true;
		cb.text.setFormat(uiFont(cb.text.text), 11, MIUIX_TEXT, LEFT);
		cb.text.antialiasing = true;
		cb.text.x = cb.box.x + cb.box.width + 6;
		cb.text.y = cb.box.y + (cb.box.height - cb.text.height) * 0.5;
	}

	function makeMiuixLabel(x:Float, y:Float, w:Int, labelText:String):FlxText
	{
		var t = new FlxText(x, y, w, labelText);
		t.setFormat(uiFont(labelText), 11, MIUIX_TEXT_SUB, LEFT);
		t.antialiasing = true;
		return t;
	}

	function styleMiuixBox(box:PsychUIBox)
	{
		if (box == null) return;
		box.tabHeight = 28;
		box.bg.color = MIUIX_CARD;
		box.bg.alpha = 0.0; // We render the rounded HyperOS squircle card right behind it
		box.selectedStyle.bgColor = MIUIX_PRIMARY;
		box.selectedStyle.textColor = 0xFFFFFFFF;
		box.selectedStyle.bgAlpha = 1.0;

		box.hoverStyle.bgColor = MIUIX_SECONDARY_HOVER;
		box.hoverStyle.textColor = 0xFFFFFFFF;
		box.hoverStyle.bgAlpha = 0.96;

		box.unselectedStyle.bgColor = MIUIX_CARD_HIGH;
		box.unselectedStyle.textColor = MIUIX_TEXT_SUB;
		box.unselectedStyle.bgAlpha = 0.94;

		box.updateTabs();
		var tabW:Int = (box.tabs.length > 0) ? Std.int(box.bg.width / box.tabs.length) : 120;
		var tabGfx:FlxGraphic = makeMiuixTabGraphic(tabW, box.tabHeight, 9);
		for (tab in box.tabs)
		{
			if (tab == null) continue;
			tab.loadGraphic(tabGfx);
			tab.scale.set(1, 1);
			tab.updateHitbox();
			tab.antialiasing = true;
			if (tab.text != null)
			{
				tab.text.setFormat(uiFont(tab.text.text), 12, 0xFFFFFFFF, CENTER);
				tab.text.bold = true;
				tab.text.antialiasing = true;
			}
		}
		box.forceCheckNext = true;
	}

	function toggleAnimCardCollapse(?forceState:Null<Bool> = null)
	{
		animCardCollapsed = (forceState != null) ? forceState : !animCardCollapsed;
		animCardBg.visible = !animCardCollapsed;
		animsTxt.visible = !animCardCollapsed;
		animCardHint.visible = !animCardCollapsed;
		btnCollapseAnimCard.label = animCardCollapsed ? "+" : "-";
	}

	function toggleSettingsCardCollapse(?forceState:Null<Bool> = null)
	{
		settingsCardCollapsed = (forceState != null) ? forceState : !settingsCardCollapsed;
		settingsCardBg.visible = !settingsCardCollapsed;
		UI_box.visible = !settingsCardCollapsed;
		UI_box.active = !settingsCardCollapsed;
		btnCollapseSettingsCard.label = settingsCardCollapsed ? "+" : "-";
	}

	function toggleCharCardCollapse(?forceState:Null<Bool> = null)
	{
		charCardCollapsed = (forceState != null) ? forceState : !charCardCollapsed;
		charCardBg.visible = !charCardCollapsed;
		UI_characterbox.visible = !charCardCollapsed;
		UI_characterbox.active = !charCardCollapsed;
		btnCollapseCharCard.label = charCardCollapsed ? "+" : "-";
	}

	function toggleHealthCardCollapse(?forceState:Null<Bool> = null)
	{
		healthCardCollapsed = (forceState != null) ? forceState : !healthCardCollapsed;
		if (healthCardBg != null) healthCardBg.visible = !healthCardCollapsed;
		if (healthBar != null) healthBar.visible = !healthCardCollapsed;
		if (healthIcon != null) healthIcon.visible = !healthCardCollapsed;
		if (btnCollapseHealthCard != null) btnCollapseHealthCard.label = healthCardCollapsed ? "+" : "-";
	}

	function toggleAllHudCollapse()
	{
		allHudCollapsed = !allHudCollapsed;
		toggleAnimCardCollapse(allHudCollapsed);
		toggleSettingsCardCollapse(allHudCollapsed);
		toggleCharCardCollapse(allHudCollapsed);
		toggleHealthCardCollapse(allHudCollapsed);
		btnToggleAllHUD.label = allHudCollapsed
			? tr('charedit_show_ui', 'Show UI (TAB)', 'Mostrar UI (TAB)')
			: tr('charedit_hide_ui', 'Hide UI (TAB)', 'Ocultar UI (TAB)');
	}

	function resetAllCardPositions()
	{
		animCardX = 16;
		animCardY = 56;
		syncAnimCardPosition();

		if (UI_box != null)
		{
			UI_box.setPosition(FlxG.width - RIGHT_CARD_W - 16, 88);
			lastSettingsBoxPos.set(UI_box.x, UI_box.y);
			syncSettingsCardPosition();
		}
		if (UI_characterbox != null)
		{
			UI_characterbox.setPosition(FlxG.width - RIGHT_CARD_W - 16, 266);
			lastCharBoxPos.set(UI_characterbox.x, UI_characterbox.y);
			syncCharCardPosition();
		}
		healthCardX = 16;
		healthCardY = FlxG.height - 165;
		syncHealthCardPosition();
	}

	function syncHealthCardPosition()
	{
		if (healthCardHeader == null) return;
		healthCardHeader.setPosition(healthCardX, healthCardY);
		healthCardLabel.setPosition(healthCardX + 16, healthCardY + 7);
		btnCollapseHealthCard.setPosition(healthCardX + 606, healthCardY + 5);
		healthCardBg.setPosition(healthCardX, healthCardY + 30);
		if (healthBar != null) healthBar.setPosition(healthCardX + 20, healthCardY + 97);
		if (healthIcon != null) healthIcon.setPosition(healthCardX - 16, healthCardY + 23);
	}

	function syncAnimCardPosition()
	{
		if (animCardHeader == null) return;
		animCardHeader.setPosition(animCardX, animCardY);
		animCardTitle.setPosition(animCardX + 16, animCardY + 8);
		btnCollapseAnimCard.setPosition(animCardX + 252, animCardY + 5);
		animCardBg.setPosition(animCardX, animCardY + 30);
		animsTxt.setPosition(animCardX + 14, animCardY + 40);
		animCardHint.setPosition(animCardX + 12, animCardY + 365);
	}

	function syncSettingsCardPosition()
	{
		if (UI_box == null || settingsCardHeader == null) return;
		settingsCardHeader.setPosition(UI_box.x, UI_box.y - 30);
		settingsCardTitle.setPosition(UI_box.x + 16, UI_box.y - 23);
		btnCollapseSettingsCard.setPosition(UI_box.x + RIGHT_CARD_W - 34, UI_box.y - 25);
		settingsCardBg.setPosition(UI_box.x, UI_box.y);
	}

	function syncCharCardPosition()
	{
		if (UI_characterbox == null || charCardHeader == null) return;
		charCardHeader.setPosition(UI_characterbox.x, UI_characterbox.y - 30);
		charCardTitle.setPosition(UI_characterbox.x + 16, UI_characterbox.y - 23);
		btnCollapseCharCard.setPosition(UI_characterbox.x + RIGHT_CARD_W - 34, UI_characterbox.y - 25);
		charCardBg.setPosition(UI_characterbox.x, UI_characterbox.y);
	}

	function addHelpScreen()
	{
		var str:Array<String> = isPortuguese() ? [
			"CÂMERA & INTERFACE",
			"TAB ou Duplo Clique na Janela - Mostrar / Ocultar UI",
			"Arrastar Barras Superiores - Mover Qualquer Painel",
			"E / Q - Zoom da Câmera (Aproximar / Afastar)",
			"J / K / L / I - Mover Câmera",
			"R - Resetar Zoom da Câmera",
			"",
			"PERSONAGEM & OFFSETS",
			"Ctrl + R - Resetar Offset Atual",
			"Ctrl + C / Ctrl + V - Copiar / Colar Offset",
			"Ctrl + Z - Desfazer Última Alteração de Offset",
			"W / S - Animação Anterior / Próxima",
			"Space - Repetir Animação",
			"Setas / Clique Direito + Arrastar - Mover Offset",
			"A / D - Avançar / Voltar Frame",
			"",
			"OUTROS",
			"F12 - Alternar Silhuetas",
			"Segure Shift - Mover Offsets 10x e Câmera 4x mais rápido",
			"Segure Ctrl - Mover Câmera 4x mais devagar"
		] : [
			"CAMERA & INTERFACE",
			"TAB or Double-Click Window - Show / Hide UI",
			"Drag Top Headers - Move Any Panel",
			"E / Q - Camera Zoom In / Out",
			"J / K / L / I - Move Camera",
			"R - Reset Camera Zoom",
			"",
			"CHARACTER & OFFSETS",
			"Ctrl + R - Reset Current Offset",
			"Ctrl + C / Ctrl + V - Copy / Paste Offset",
			"Ctrl + Z - Undo Last Paste or Reset",
			"W / S - Previous / Next Animation",
			"Space - Replay Animation",
			"Arrow Keys / Mouse & Right Click - Move Offset",
			"A / D - Frame Advance (Back / Forward)",
			"",
			"OTHER",
			"F12 - Toggle Silhouettes",
			"Hold Shift - Move Offsets 10x faster and Camera 4x faster",
			"Hold Control - Move camera 4x slower"
		];

		helpBg = new FlxSprite(0, 0);
		helpBg.loadGraphic(makeMiuixCardGraphic(FlxG.width, FlxG.height, 0xFF000000, 0, 0xFF000000, 0, 0.78));
		helpBg.scrollFactor.set();
		helpBg.cameras = [camHUD];
		helpBg.active = helpBg.visible = false;
		add(helpBg);

		helpTexts = new FlxSpriteGroup();
		helpTexts.cameras = [camHUD];

		var modalCard = new FlxSprite(0, 0);
		modalCard.loadGraphic(makeMiuixCardGraphic(680, 560, MIUIX_CARD, 22, MIUIX_OUTLINE, 1.2, 0.98));
		modalCard.antialiasing = true;
		modalCard.scrollFactor.set();
		modalCard.screenCenter();
		modalCard.active = false;
		helpTexts.add(modalCard);

		for (i => txt in str)
		{
			if(txt.length < 1) continue;

			var isHeader = (txt.indexOf(' - ') == -1);
			var helpText = new FlxText(0, 0, 620, txt, isHeader ? 14 : 13);
			helpText.setFormat(uiFont(txt), isHeader ? 14 : 13, isHeader ? MIUIX_ACCENT_CYAN : MIUIX_TEXT, CENTER);
			helpText.bold = isHeader;
			helpText.antialiasing = true;
			helpText.scrollFactor.set();
			helpText.screenCenter();
			helpText.y += ((i - str.length/2) * 25) + 12;
			helpText.active = false;
			helpTexts.add(helpText);
		}
		helpTexts.active = helpTexts.visible = false;
		add(helpTexts);
	}

	function addCharacter(reload:Bool = false)
	{
		var pos = -1;
		if(character != null)
		{
			pos = members.indexOf(character);
			remove(character);
			character.destroy();
		}

		var isPlayer = (reload ? character.isPlayer : (_forceIsPlayer != null ? _forceIsPlayer : !predictCharacterIsNotPlayer(_char)));
		character = new Character(0, 0, _char, isPlayer);
		if(!reload && _forceIsPlayer == null && character.editorIsPlayer != null && isPlayer != character.editorIsPlayer)
		{
			character.isPlayer = !character.isPlayer;
			character.flipX = (character.originalFlipX != character.isPlayer);
			if(check_player != null) check_player.checked = character.isPlayer;
		}
		_forceIsPlayer = null;
		character.debugMode = true;
		character.missingCharacter = false;

		if(pos > -1) insert(pos, character);
		else add(character);
		updateCharacterPositions();
		reloadAnimList();
		if(healthBar != null && healthIcon != null) updateHealthBar();
		if(topBarTitle != null) topBarTitle.text = tr('charedit_title', 'CHARACTER EDITOR', 'EDITOR DE PERSONAGEM') + '  •  ' + _char;
	}

	function makeUIMenu()
	{
		var rightX:Float = FlxG.width - RIGHT_CARD_W - 16;

		// Card 2: Settings & Ghost Card (UI_box)
		settingsCardBg = new FlxSprite(rightX, 88);
		settingsCardBg.loadGraphic(makeMiuixCardGraphic(RIGHT_CARD_W, 134, MIUIX_CARD, 16, MIUIX_OUTLINE, 1.0, 0.94));
		settingsCardBg.antialiasing = true;
		settingsCardBg.scrollFactor.set();
		settingsCardBg.cameras = [camHUD];
		add(settingsCardBg);

		settingsCardHeader = new FlxSprite(rightX, 58);
		settingsCardHeader.loadGraphic(makeMiuixHeaderGraphic(RIGHT_CARD_W, 30, MIUIX_CARD_HEADER, MIUIX_PRIMARY, 13, MIUIX_OUTLINE));
		settingsCardHeader.antialiasing = true;
		settingsCardHeader.scrollFactor.set();
		settingsCardHeader.cameras = [camHUD];
		add(settingsCardHeader);

		var setTitleStr:String = tr('charedit_settings_ghost', 'SETTINGS & GHOST', 'CONFIGURAÇÕES & GHOST');
		settingsCardTitle = new FlxText(rightX + 16, 65, RIGHT_CARD_W - 60, setTitleStr);
		settingsCardTitle.setFormat(uiFont(setTitleStr), 12, MIUIX_TEXT, LEFT);
		settingsCardTitle.bold = true;
		settingsCardTitle.antialiasing = true;
		settingsCardTitle.scrollFactor.set();
		settingsCardTitle.cameras = [camHUD];
		add(settingsCardTitle);

		UI_box = new PsychUIBox(rightX, 88, RIGHT_CARD_W, 108, ['Ghost', 'Settings']);
		UI_box.scrollFactor.set();
		UI_box.cameras = [camHUD];
		UI_box.canMinimize = false;
		styleMiuixBox(UI_box);

		btnCollapseSettingsCard = new PsychUIButton(rightX + RIGHT_CARD_W - 34, 63, "-", function() {
			toggleSettingsCardCollapse();
		}, 24, 20);
		styleMiuixButton(btnCollapseSettingsCard, MIUIX_SECONDARY_BTN, MIUIX_PRIMARY, 8);
		btnCollapseSettingsCard.scrollFactor.set();
		btnCollapseSettingsCard.cameras = [camHUD];

		// Card 3: Character & Animations Inspector (UI_characterbox)
		charCardBg = new FlxSprite(rightX, 266);
		charCardBg.loadGraphic(makeMiuixCardGraphic(RIGHT_CARD_W, 326, MIUIX_CARD, 16, MIUIX_OUTLINE, 1.0, 0.94));
		charCardBg.antialiasing = true;
		charCardBg.scrollFactor.set();
		charCardBg.cameras = [camHUD];
		add(charCardBg);

		charCardHeader = new FlxSprite(rightX, 236);
		charCardHeader.loadGraphic(makeMiuixHeaderGraphic(RIGHT_CARD_W, 30, MIUIX_CARD_HEADER, MIUIX_ACCENT_CYAN, 13, MIUIX_OUTLINE));
		charCardHeader.antialiasing = true;
		charCardHeader.scrollFactor.set();
		charCardHeader.cameras = [camHUD];
		add(charCardHeader);

		var charTitleStr:String = tr('charedit_char_inspector', 'CHARACTER & ANIMATIONS', 'PERSONAGEM & ANIMAÇÕES');
		charCardTitle = new FlxText(rightX + 16, 243, RIGHT_CARD_W - 60, charTitleStr);
		charCardTitle.setFormat(uiFont(charTitleStr), 12, MIUIX_TEXT, LEFT);
		charCardTitle.bold = true;
		charCardTitle.antialiasing = true;
		charCardTitle.scrollFactor.set();
		charCardTitle.cameras = [camHUD];
		add(charCardTitle);

		UI_characterbox = new PsychUIBox(rightX, 266, RIGHT_CARD_W, 300, ['Animations', 'Character']);
		UI_characterbox.scrollFactor.set();
		UI_characterbox.cameras = [camHUD];
		UI_characterbox.canMinimize = false;
		styleMiuixBox(UI_characterbox);

		btnCollapseCharCard = new PsychUIButton(rightX + RIGHT_CARD_W - 34, 241, "-", function() {
			toggleCharCardCollapse();
		}, 24, 20);
		styleMiuixButton(btnCollapseCharCard, MIUIX_SECONDARY_BTN, MIUIX_PRIMARY, 8);
		btnCollapseCharCard.scrollFactor.set();
		btnCollapseCharCard.cameras = [camHUD];

		add(UI_characterbox);
		add(UI_box);
		add(btnCollapseSettingsCard);
		add(btnCollapseCharCard);

		lastSettingsBoxPos.set(UI_box.x, UI_box.y);
		lastCharBoxPos.set(UI_characterbox.x, UI_characterbox.y);

		addGhostUI();
		addSettingsUI();
		addAnimationsUI();
		addCharacterUI();

		UI_box.selectedName = 'Settings';
		UI_characterbox.selectedName = 'Character';

		#if mobile
		initMobileCharControls();
		#end
	}

	#if mobile
	function initMobileCharControls()
	{
		var mkBtn = function(x:Float, y:Float, w:Int, h:Int, label:String, cb:Void->Void):PsychUIButton
		{
			var b = new PsychUIButton(x, y, label, cb, w, h);
			styleMiuixButton(b, MIUIX_SECONDARY_BTN, FlxColor.WHITE, 6);
			b.scrollFactor.set();
			b.cameras = [camHUD];
			add(b);
			return b;
		};

		var cx = Math.max(308, (FlxG.width - 520) * 0.5);
		var ty:Float = 46;
		var bh = 30;

		// Top bar: Anim & View controls
		mkBtn(cx, ty, 64, bh, '< Anim', function() mobileAnimDelta = -1);
		mkBtn(cx + 68, ty, 64, bh, 'Anim >', function() mobileAnimDelta = 1);
		mkBtn(cx + 136, ty, 64, bh, 'Replay', function() mobileReplayPressed = true);
		mobileBtnFrmPrev = mkBtn(cx + 204, ty, 52, bh, 'Frm-', function() {});
		mobileBtnFrmNext = mkBtn(cx + 260, ty, 52, bh, 'Frm+', function() {});
		mobileBtnZoomOut = mkBtn(cx + 318, ty, 38, bh, 'Z-', function() {});
		mkBtn(cx + 360, ty, 34, bh, '1x', function() {
			FlxG.camera.zoom = 1;
			cameraZoomText.text = 'Zoom: 1x';
		});
		mobileBtnZoomIn = mkBtn(cx + 398, ty, 38, bh, 'Z+', function() {});
		mkBtn(cx + 442, ty, 44, bh, 'HUD', toggleAllHudCollapse);
		mkBtn(cx + 490, ty, 50, bh, 'Silh', function() silhouettes.visible = !silhouettes.visible);
		mkBtn(cx + 544, ty, 48, bh, 'Exit', function() {
			if (!_goToPlayState)
			{
				if (!unsavedProgress)
				{
					MusicBeatState.switchState(new states.editors.MasterEditorMenu());
					FlxG.sound.playMusic(Paths.music('freakyMenu'));
				}
				else openSubState(new ExitConfirmationPrompt());
			}
			else
			{
				FlxG.mouse.visible = false;
				MusicBeatState.switchState(new PlayState());
			}
		});

		// Bottom-center bar: Offset / Camera D-pad + Shift / Reset / Undo
		var bx = Math.max(310, (FlxG.width - 420) * 0.5);
		var by:Float = FlxG.height - 96;

		mobileBtnMode = mkBtn(bx, by, 108, 34, 'Mode: OFFSET', function() {
			mobileCamMode = !mobileCamMode;
			mobileBtnMode.label = mobileCamMode ? 'Mode: CAM' : 'Mode: OFFSET';
		});
		mobileBtnShift = mkBtn(bx, by + 40, 52, 34, 'x1', function() {
			mobileShiftMode = !mobileShiftMode;
			mobileBtnShift.label = mobileShiftMode ? 'x10' : 'x1';
		});
		mkBtn(bx + 56, by + 40, 52, 34, 'Undo', function() mobileUndoOffsetPressed = true);
		mkBtn(bx + 114, by + 40, 56, 34, 'Reset', function() mobileResetOffsetPressed = true);

		var dpadX:Float = bx + 186;
		mobileBtnLeft = mkBtn(dpadX, by + 20, 50, 44, '<', function() {});
		mobileBtnUp = mkBtn(dpadX + 54, by - 4, 50, 38, '^', function() {});
		mobileBtnDown = mkBtn(dpadX + 54, by + 38, 50, 38, 'v', function() {});
		mobileBtnRight = mkBtn(dpadX + 108, by + 20, 50, 44, '>', function() {});
	}

	function isMobileBtnHeld(btn:PsychUIButton):Bool
	{
		if (btn == null || !btn.visible) return false;
		#if FLX_TOUCH
		for (t in FlxG.touches.list)
		{
			if (t.pressed && btn.overlapsPoint(t.getWorldPosition(camHUD), true, camHUD))
				return true;
		}
		#end
		if (FlxG.mouse.pressed && btn.overlapsPoint(FlxG.mouse.getWorldPosition(camHUD), true, camHUD))
			return true;
		return false;
	}
	#end

	var ghostAlpha:Float = 0.6;
	function addGhostUI()
	{
		var tab_group = UI_box.getTab('Ghost').menu;

		var makeGhostButton = new PsychUIButton(16, 14, tr('charedit_make_ghost', 'Make Ghost', 'Criar Ghost'), function() {
			var anim = anims[curAnim];
			if(!character.isAnimationNull())
			{
				var myAnim = anims[curAnim];
				if(!character.isAnimateAtlas)
				{
					ghost.loadGraphic(character.graphic);
					ghost.frames.frames = character.frames.frames;
					ghost.animation.copyFrom(character.animation);
					ghost.animation.play(character.animation.curAnim.name, true, false, character.animation.curAnim.curFrame);
					ghost.animation.pause();
				}
				else if(myAnim != null)
				{
					if(animateGhost == null)
					{
						animateGhost = new FlxAnimate(ghost.x, ghost.y);
						animateGhost.showPivot = false;
						insert(members.indexOf(ghost), animateGhost);
						animateGhost.active = false;
					}

					if(animateGhost == null || animateGhostImage != character.imageFile)
						Paths.loadAnimateAtlas(animateGhost, character.imageFile);
					
					if(myAnim.indices != null && myAnim.indices.length > 0)
						animateGhost.anim.addBySymbolIndices('anim', myAnim.name, myAnim.indices, 0, false);
					else
						animateGhost.anim.addBySymbol('anim', myAnim.name, 0, false);

					animateGhost.anim.play('anim', true, false, character.atlas.anim.curFrame);
					animateGhost.anim.pause();

					animateGhostImage = character.imageFile;
				}
				
				var spr:FlxSprite = !character.isAnimateAtlas ? ghost : animateGhost;
				if(spr != null)
				{
					spr.setPosition(character.x, character.y);
					spr.antialiasing = character.antialiasing;
					spr.flipX = character.flipX;
					spr.alpha = ghostAlpha;

					spr.scale.set(character.scale.x, character.scale.y);
					spr.updateHitbox();

					spr.offset.set(character.offset.x, character.offset.y);
					spr.visible = true;

					var otherSpr:FlxSprite = (spr == animateGhost) ? ghost : animateGhost;
					if(otherSpr != null) otherSpr.visible = false;
				}
				trace('created ghost image');
			}
		}, 105, 24);
		styleMiuixButton(makeGhostButton, MIUIX_PRIMARY, MIUIX_PRIMARY_HOVER, 8);

		var highlightGhost = new PsychUICheckBox(135, makeGhostButton.y + 3, tr('charedit_highlight_ghost', 'Highlight Ghost', 'Destacar Ghost'), 130);
		styleMiuixCheckBox(highlightGhost);
		highlightGhost.onClick = function()
		{
			var value = highlightGhost.checked ? 125 : 0;
			ghost.colorTransform.redOffset = value;
			ghost.colorTransform.greenOffset = value;
			ghost.colorTransform.blueOffset = value;
			if(animateGhost != null)
			{
				animateGhost.colorTransform.redOffset = value;
				animateGhost.colorTransform.greenOffset = value;
				animateGhost.colorTransform.blueOffset = value;
			}
		};

		var ghostAlphaSlider = new PsychUISlider(24, makeGhostButton.y + 30, function(v:Float)
		{
			ghostAlpha = v;
			ghost.alpha = ghostAlpha;
			if(animateGhost != null) animateGhost.alpha = ghostAlpha;

		}, ghostAlpha, 0, 1, 220, MIUIX_PRIMARY, 0xFFFFFFFF);
		ghostAlphaSlider.label = tr('charedit_opacity', 'Opacity:', 'Opacidade:');
		ghostAlphaSlider.bar.loadGraphic(makeMiuixCardGraphic(220, 6, MIUIX_PRIMARY, 3, 0, 0, 0.95));
		ghostAlphaSlider.bar.scale.set(1, 1);
		ghostAlphaSlider.bar.updateHitbox();
		ghostAlphaSlider.bar.color = FlxColor.WHITE;
		ghostAlphaSlider.bar.antialiasing = true;
		var knobGfx:FlxGraphic = FlxG.bitmap.get('miuix_v2_slider_knob_14');
		if (knobGfx == null)
			knobGfx = FlxG.bitmap.add(backend.ui.MiuixUI.makeCircleBitmap(14, 0xFFFFFFFF), false, 'miuix_v2_slider_knob_14');
		ghostAlphaSlider.handle.loadGraphic(knobGfx);
		ghostAlphaSlider.handle.scale.set(1, 1);
		ghostAlphaSlider.handle.updateHitbox();
		ghostAlphaSlider.handle.color = FlxColor.WHITE;
		ghostAlphaSlider.handle.antialiasing = true;
		ghostAlphaSlider.labelText.setFormat(uiFont(ghostAlphaSlider.label), 11, MIUIX_TEXT_SUB, CENTER);
		ghostAlphaSlider.labelText.antialiasing = true;
		ghostAlphaSlider.minText.setFormat(uiFont(), 10, MIUIX_TEXT_SUB, CENTER);
		ghostAlphaSlider.maxText.setFormat(uiFont(), 10, MIUIX_TEXT_SUB, CENTER);
		ghostAlphaSlider.valueText.setFormat(uiFont(), 11, MIUIX_ACCENT_CYAN, CENTER);
		ghostAlphaSlider.valueText.bold = true;

		tab_group.add(makeGhostButton);
		tab_group.add(highlightGhost);
		tab_group.add(ghostAlphaSlider);
	}

	var check_player:PsychUICheckBox;
	var charDropDown:PsychUIDropDownMenu;
	function addSettingsUI()
	{
		var tab_group = UI_box.getTab('Settings').menu;

		check_player = new PsychUICheckBox(16, 62, tr('charedit_playable_char', 'Playable Character', 'Personagem Jogável'), 150);
		check_player.checked = character.isPlayer;
		styleMiuixCheckBox(check_player);
		check_player.onClick = function()
		{
			character.isPlayer = !character.isPlayer;
			character.flipX = !character.flipX;
			updateCharacterPositions();
			updatePointerPos(false);
		};

		var reloadCharacter = new PsychUIButton(246, 24, tr('charedit_reload_char', 'Reload Char', 'Recarregar'), function()
		{
			addCharacter(true);
			updatePointerPos();
			reloadCharacterOptions();
			reloadCharacterDropDown();
		}, 134, 24);
		styleMiuixButton(reloadCharacter, MIUIX_SECONDARY_BTN, MIUIX_PRIMARY, 8);

		var templateCharacter = new PsychUIButton(246, 56, tr('charedit_load_template', 'Load Template', 'Carregar Modelo'), function()
		{
			var _template:CharacterFile =
			{
				animations: [
					newAnim('idle', 'BF idle dance'),
					newAnim('singLEFT', 'BF NOTE LEFT0'),
					newAnim('singDOWN', 'BF NOTE DOWN0'),
					newAnim('singUP', 'BF NOTE UP0'),
					newAnim('singRIGHT', 'BF NOTE RIGHT0')
				],
				no_antialiasing: false,
				flip_x: false,
				healthicon: 'face',
				image: 'characters/BOYFRIEND',
				sing_duration: 4,
				scale: 1,
				healthbar_colors: [161, 161, 161],
				camera_position: [0, 0],
				position: [0, 0],
				vocals_file: null
			};

			character.loadCharacterFile(_template);
			character.missingCharacter = false;
			character.color = FlxColor.WHITE;
			character.alpha = 1;
			reloadAnimList();
			reloadCharacterOptions();
			updateCharacterPositions();
			updatePointerPos();
			reloadCharacterDropDown();
			updateHealthBar();
		}, 134, 24);
		styleMiuixButton(templateCharacter, MIUIX_DANGER, MIUIX_DANGER_HOVER, 8);

		charDropDown = new PsychUIDropDownMenu(16, 26, [''], function(index:Int, intended:String)
		{
			if(intended == null || intended.length < 1) return;

			var characterPath = 'characters/$intended.json';
			var path:String = Paths.getPath(characterPath, TEXT, null, true);
			#if MODS_ALLOWED
			if (FileSystem.exists(path))
			#else
			if (Assets.exists(path))
			#end
			{
				_char = intended;
				check_player.checked = character.isPlayer;
				addCharacter();
				reloadCharacterOptions();
				reloadCharacterDropDown();
				updatePointerPos();
			}
			else
			{
				reloadCharacterDropDown();
				FlxG.sound.play(Paths.sound('cancelMenu'));
			}
		}, 190);
		reloadCharacterDropDown();
		charDropDown.selectedLabel = _char;
		styleMiuixDropDown(charDropDown);

		tab_group.add(makeMiuixLabel(charDropDown.x, charDropDown.y - 16, 150, tr('charedit_character_label', 'Character:', 'Personagem:')));
		tab_group.add(check_player);
		tab_group.add(reloadCharacter);
		tab_group.add(templateCharacter);
		tab_group.add(charDropDown);
	}

	var animationDropDown:PsychUIDropDownMenu;
	var animationInputText:PsychUIInputText;
	var animationNameInputText:PsychUIInputText;
	var animationIndicesInputText:PsychUIInputText;
	var animationFramerate:PsychUINumericStepper;
	var animationLoopCheckBox:PsychUICheckBox;
	function addAnimationsUI()
	{
		var tab_group = UI_characterbox.getTab('Animations').menu;

		animationInputText = new PsychUIInputText(16, 82, 175, '', 8);
		styleMiuixInput(animationInputText);

		animationNameInputText = new PsychUIInputText(16, 130, 210, '', 8);
		styleMiuixInput(animationNameInputText);

		animationIndicesInputText = new PsychUIInputText(16, 178, 362, '', 8);
		styleMiuixInput(animationIndicesInputText);

		animationFramerate = new PsychUINumericStepper(244, 82, 1, 24, 0, 240, 0, 54);
		styleMiuixStepper(animationFramerate);

		animationLoopCheckBox = new PsychUICheckBox(244, 129, tr('charedit_should_loop', 'Should it Loop?', 'Repetir (Loop)?'), 126);
		styleMiuixCheckBox(animationLoopCheckBox);

		animationDropDown = new PsychUIDropDownMenu(16, 30, [''], function(selectedAnimation:Int, pressed:String) {
			var anim:AnimArray = character.animationsArray[selectedAnimation];
			animationInputText.text = anim.anim;
			animationNameInputText.text = anim.name;
			animationLoopCheckBox.checked = anim.loop;
			animationFramerate.value = anim.fps;

			var indicesStr:String = anim.indices.toString();
			animationIndicesInputText.text = indicesStr.substr(1, indicesStr.length - 2);
		}, 190);

		var addUpdateButton = new PsychUIButton(36, 224, tr('charedit_add_update', 'Add/Update', 'Adicionar/Atualizar'), function() {
			var indicesText = animationIndicesInputText.text.trim();
			var indices:Array<Int> = [];
			if(indicesText.length > 0)
			{
				var indicesStr:Array<String> = animationIndicesInputText.text.trim().split(',');
				if(indicesStr.length > 0)
				{
					for (ind in indicesStr)
					{
						if(ind.contains('-'))
						{
							var splitIndices:Array<String> = ind.split('-');
							var indexStart:Int = Std.parseInt(splitIndices[0]);
							if(Math.isNaN(indexStart) || indexStart < 0) indexStart = 0;
	
							var indexEnd:Int = Std.parseInt(splitIndices[1]);
							if(Math.isNaN(indexEnd) || indexEnd < indexStart) indexEnd = indexStart;
	
							for (index in indexStart...indexEnd+1)
								indices.push(index);
						}
						else
						{
							var index:Int = Std.parseInt(ind);
							if(!Math.isNaN(index) && index > -1)
								indices.push(index);
						}
					}
				}
			}

			var lastAnim:String = (character.animationsArray[curAnim] != null) ? character.animationsArray[curAnim].anim : '';
			var lastOffsets:Array<Int> = [0, 0];
			for (anim in character.animationsArray)
				if(animationInputText.text == anim.anim) {
					lastOffsets = anim.offsets;
					if(character.hasAnimation(animationInputText.text))
					{
						if(!character.isAnimateAtlas) character.animation.remove(animationInputText.text);
						else @:privateAccess character.atlas.anim.animsMap.remove(animationInputText.text);
					}
					character.animationsArray.remove(anim);
				}

			var addedAnim:AnimArray = newAnim(animationInputText.text, animationNameInputText.text);
			addedAnim.fps = Math.round(animationFramerate.value);
			addedAnim.loop = animationLoopCheckBox.checked;
			addedAnim.indices = indices;
			addedAnim.offsets = lastOffsets;
			addAnimation(addedAnim.anim, addedAnim.name, addedAnim.fps, addedAnim.loop, addedAnim.indices);
			character.animationsArray.push(addedAnim);

			reloadAnimList();
			@:arrayAccess curAnim = Std.int(Math.max(0, character.animationsArray.indexOf(addedAnim)));
			character.playAnim(addedAnim.anim, true);
			trace('Added/Updated animation: ' + animationInputText.text);
		}, 152, 26);
		styleMiuixButton(addUpdateButton, MIUIX_PRIMARY, MIUIX_PRIMARY_HOVER, 8);

		var removeButton = new PsychUIButton(208, 224, tr('charedit_remove', 'Remove', 'Remover'), function() {
			for (anim in character.animationsArray)
				if(animationInputText.text == anim.anim)
				{
					var resetAnim = false;
					if(anim.anim == character.getAnimationName()) resetAnim = true;
					if(character.hasAnimation(anim.anim))
					{
						if(!character.isAnimateAtlas) character.animation.remove(anim.anim);
						else @:privateAccess character.atlas.anim.animsMap.remove(anim.anim);
						character.animOffsets.remove(anim.anim);
						character.animationsArray.remove(anim);
					}

					if(resetAnim && character.animationsArray.length > 0) {
						curAnim = FlxMath.wrap(curAnim, 0, anims.length-1);
						character.playAnim(anims[curAnim].anim, true);
					}
					reloadAnimList();
					trace('Removed animation: ' + animationInputText.text);
					break;
				}
		}, 152, 26);
		styleMiuixButton(removeButton, MIUIX_DANGER, MIUIX_DANGER_HOVER, 8);

		var autoXmlAnimsBtn = new PsychUIButton(244, animationDropDown.y - 2, tr('charedit_auto_xml', 'Auto XML Anims', 'Auto XML Anims'), function() {
			autoDetectXMLAnimations();
		}, 136, 24);
		styleMiuixButton(autoXmlAnimsBtn, MIUIX_SUCCESS, MIUIX_SUCCESS_HOVER, 8);

		reloadAnimList();
		animationDropDown.selectedLabel = anims[0] != null ? anims[0].anim : '';
		styleMiuixDropDown(animationDropDown);

		tab_group.add(makeMiuixLabel(animationDropDown.x, animationDropDown.y - 16, 150, tr('charedit_animations', 'Animations:', 'Animações:')));
		tab_group.add(makeMiuixLabel(animationInputText.x, animationInputText.y - 16, 140, tr('charedit_anim_name', 'Animation name:', 'Nome da Animação:')));
		tab_group.add(makeMiuixLabel(animationFramerate.x, animationFramerate.y - 16, 120, tr('charedit_framerate', 'Framerate:', 'Taxa de Quadros:')));
		tab_group.add(makeMiuixLabel(animationNameInputText.x, animationNameInputText.y - 16, 190, tr('charedit_anim_symbol', 'Animation Symbol Name/Tag:', 'Prefixo XML / Tag:')));
		tab_group.add(makeMiuixLabel(animationIndicesInputText.x, animationIndicesInputText.y - 16, 260, tr('charedit_anim_indices', 'ADVANCED - Animation Indices:', 'AVANÇADO - Índices de Frames:')));

		tab_group.add(animationInputText);
		tab_group.add(animationNameInputText);
		tab_group.add(animationIndicesInputText);
		tab_group.add(animationFramerate);
		tab_group.add(animationLoopCheckBox);
		tab_group.add(addUpdateButton);
		tab_group.add(removeButton);
		tab_group.add(autoXmlAnimsBtn);
		tab_group.add(animationDropDown);
	}

	var imageInputText:PsychUIInputText;
	var healthIconInputText:PsychUIInputText;
	var vocalsInputText:PsychUIInputText;

	var singDurationStepper:PsychUINumericStepper;
	var scaleStepper:PsychUINumericStepper;
	var positionXStepper:PsychUINumericStepper;
	var positionYStepper:PsychUINumericStepper;
	var positionCameraXStepper:PsychUINumericStepper;
	var positionCameraYStepper:PsychUINumericStepper;

	var flipXCheckBox:PsychUICheckBox;
	var noAntialiasingCheckBox:PsychUICheckBox;

	var healthColorStepperR:PsychUINumericStepper;
	var healthColorStepperG:PsychUINumericStepper;
	var healthColorStepperB:PsychUINumericStepper;
	function addCharacterUI()
	{
		var tab_group = UI_characterbox.getTab('Character').menu;

		imageInputText = new PsychUIInputText(16, 28, 216, character.imageFile, 8);
		styleMiuixInput(imageInputText);

		var reloadImage = new PsychUIButton(246, imageInputText.y - 3, tr('charedit_reload_img', 'Reload Image', 'Recarregar Img'), function()
		{
			var lastAnim = character.getAnimationName();
			character.imageFile = imageInputText.text;
			reloadCharacterImage();
			// only auto-replace animations on reload image if none of the current animations exist in the new XML
			if (!hasAnyValidXMLAnimation())
				autoDetectXMLAnimations();
			if(!character.isAnimationNull()) {
				character.playAnim(lastAnim, true);
			}
		}, 134, 22);
		styleMiuixButton(reloadImage, MIUIX_SECONDARY_BTN, MIUIX_PRIMARY, 8);

		var decideIconColor = new PsychUIButton(246, reloadImage.y + 27, tr('charedit_get_icon_color', 'Get Icon Color', 'Cor do Ícone'), function()
		{
			var coolColor:FlxColor = FlxColor.fromInt(CoolUtil.dominantColor(healthIcon));
			character.healthColorArray[0] = coolColor.red;
			character.healthColorArray[1] = coolColor.green;
			character.healthColorArray[2] = coolColor.blue;
			updateHealthBar();
		}, 134, 22);
		styleMiuixButton(decideIconColor, MIUIX_SECONDARY_BTN, MIUIX_PRIMARY, 8);

		var autoXmlCharBtn = new PsychUIButton(246, decideIconColor.y + 27, tr('charedit_auto_xml', 'Auto XML Anims', 'Auto XML Anims'), function()
		{
			character.imageFile = imageInputText.text;
			reloadCharacterImage();
			autoDetectXMLAnimations();
		}, 134, 22);
		styleMiuixButton(autoXmlCharBtn, MIUIX_SUCCESS, MIUIX_SUCCESS_HOVER, 8);

		healthIconInputText = new PsychUIInputText(16, imageInputText.y + 36, 102, healthIcon.getCharacter(), 8);
		styleMiuixInput(healthIconInputText);

		vocalsInputText = new PsychUIInputText(128, imageInputText.y + 36, 104, character.vocalsFile != null ? character.vocalsFile : '', 8);
		styleMiuixInput(vocalsInputText);

		singDurationStepper = new PsychUINumericStepper(16, healthIconInputText.y + 56, 0.1, 4, 0, 999, 1, 44);
		styleMiuixStepper(singDurationStepper);

		scaleStepper = new PsychUINumericStepper(16, singDurationStepper.y + 40, 0.1, 1, 0.05, 10, 2, 44);
		styleMiuixStepper(scaleStepper);

		flipXCheckBox = new PsychUICheckBox(108, singDurationStepper.y, tr('charedit_flip_x', 'Flip X', 'Inverter X'), 74);
		flipXCheckBox.checked = character.flipX;
		if(character.isPlayer) flipXCheckBox.checked = !flipXCheckBox.checked;
		styleMiuixCheckBox(flipXCheckBox);
		flipXCheckBox.onClick = function() {
			character.originalFlipX = !character.originalFlipX;
			character.flipX = (character.originalFlipX != character.isPlayer);
		};

		noAntialiasingCheckBox = new PsychUICheckBox(108, scaleStepper.y, tr('charedit_no_antialias', 'No Antialiasing', 'Sem Antialiasing'), 86);
		noAntialiasingCheckBox.checked = character.noAntialiasing;
		styleMiuixCheckBox(noAntialiasingCheckBox);
		noAntialiasingCheckBox.onClick = function() {
			character.antialiasing = false;
			if(!noAntialiasingCheckBox.checked && ClientPrefs.data.antialiasing) {
				character.antialiasing = true;
			}
			character.noAntialiasing = noAntialiasingCheckBox.checked;
		};

		positionXStepper = new PsychUINumericStepper(216, singDurationStepper.y, 10, character.positionArray[0], -9000, 9000, 0, 42);
		styleMiuixStepper(positionXStepper);
		positionYStepper = new PsychUINumericStepper(302, singDurationStepper.y, 10, character.positionArray[1], -9000, 9000, 0, 42);
		styleMiuixStepper(positionYStepper);

		positionCameraXStepper = new PsychUINumericStepper(216, scaleStepper.y, 10, character.cameraPosition[0], -9000, 9000, 0, 42);
		styleMiuixStepper(positionCameraXStepper);
		positionCameraYStepper = new PsychUINumericStepper(302, scaleStepper.y, 10, character.cameraPosition[1], -9000, 9000, 0, 42);
		styleMiuixStepper(positionCameraYStepper);

		var saveCharacterButton = new PsychUIButton(254, scaleStepper.y + 42, tr('charedit_save_char', 'Save Character', 'Salvar Personagem'), function() {
			saveCharacter();
		}, 126, 26);
		styleMiuixButton(saveCharacterButton, MIUIX_PRIMARY, MIUIX_PRIMARY_HOVER, 8);

		healthColorStepperR = new PsychUINumericStepper(16, saveCharacterButton.y + 4, 20, character.healthColorArray[0], 0, 255, 0, 36);
		styleMiuixStepper(healthColorStepperR);
		healthColorStepperG = new PsychUINumericStepper(94, saveCharacterButton.y + 4, 20, character.healthColorArray[1], 0, 255, 0, 36);
		styleMiuixStepper(healthColorStepperG);
		healthColorStepperB = new PsychUINumericStepper(172, saveCharacterButton.y + 4, 20, character.healthColorArray[2], 0, 255, 0, 36);
		styleMiuixStepper(healthColorStepperB);

		tab_group.add(makeMiuixLabel(16, imageInputText.y - 15, 180, tr('charedit_image_file', 'Image file name:', 'Arquivo de Imagem:')));
		tab_group.add(makeMiuixLabel(16, healthIconInputText.y - 15, 105, tr('charedit_health_icon', 'Health Icon:', 'Ícone de Vida:')));
		tab_group.add(makeMiuixLabel(128, vocalsInputText.y - 15, 110, tr('charedit_vocals_file', 'Vocals Postfix:', 'Sufixo de Voz:')));
		tab_group.add(makeMiuixLabel(16, singDurationStepper.y - 15, 130, tr('charedit_sing_length', 'Sing Length:', 'Duração Canto:')));
		tab_group.add(makeMiuixLabel(16, scaleStepper.y - 15, 90, tr('charedit_scale', 'Scale:', 'Escala:')));
		tab_group.add(makeMiuixLabel(positionXStepper.x, positionXStepper.y - 15, 130, tr('charedit_char_xy', 'Character X/Y:', 'Posição X/Y:')));
		tab_group.add(makeMiuixLabel(positionCameraXStepper.x, positionCameraXStepper.y - 15, 130, tr('charedit_cam_xy', 'Camera X/Y:', 'Câmera X/Y:')));
		tab_group.add(makeMiuixLabel(healthColorStepperR.x, healthColorStepperR.y - 15, 160, tr('charedit_health_rgb', 'Health Bar R/G/B:', 'Cor da Barra R/G/B:')));
		tab_group.add(imageInputText);
		tab_group.add(reloadImage);
		tab_group.add(decideIconColor);
		tab_group.add(autoXmlCharBtn);
		tab_group.add(healthIconInputText);
		tab_group.add(vocalsInputText);
		tab_group.add(singDurationStepper);
		tab_group.add(scaleStepper);
		tab_group.add(flipXCheckBox);
		tab_group.add(noAntialiasingCheckBox);
		tab_group.add(positionXStepper);
		tab_group.add(positionYStepper);
		tab_group.add(positionCameraXStepper);
		tab_group.add(positionCameraYStepper);
		tab_group.add(healthColorStepperR);
		tab_group.add(healthColorStepperG);
		tab_group.add(healthColorStepperB);
		tab_group.add(saveCharacterButton);
	}

	public function UIEvent(id:String, sender:Dynamic) {
		//trace(id, sender);
		if(id == PsychUICheckBox.CLICK_EVENT)
			unsavedProgress = true;

		if(id == PsychUIInputText.CHANGE_EVENT)
		{
			if(sender == healthIconInputText) {
				var lastIcon = healthIcon.getCharacter();
				healthIcon.changeIcon(healthIconInputText.text, false);
				character.healthIcon = healthIconInputText.text;
				if(lastIcon != healthIcon.getCharacter()) updatePresence();
				unsavedProgress = true;
			}
			else if(sender == vocalsInputText)
			{
				character.vocalsFile = vocalsInputText.text;
				unsavedProgress = true;
			}
			else if(sender == imageInputText)
			{
				character.imageFile = imageInputText.text;
				unsavedProgress = true;
			}
		}
		else if(id == PsychUINumericStepper.CHANGE_EVENT)
		{
			if (sender == scaleStepper)
			{
				reloadCharacterImage();
				character.jsonScale = sender.value;
				character.scale.set(character.jsonScale, character.jsonScale);
				character.updateHitbox();
				updatePointerPos(false);
				unsavedProgress = true;
			}
			else if(sender == positionXStepper)
			{
				character.positionArray[0] = positionXStepper.value;
				updateCharacterPositions();
				unsavedProgress = true;
			}
			else if(sender == positionYStepper)
			{
				character.positionArray[1] = positionYStepper.value;
				updateCharacterPositions();
				unsavedProgress = true;
			}
			else if(sender == singDurationStepper)
			{
				character.singDuration = singDurationStepper.value;
				unsavedProgress = true;
			}
			else if(sender == positionCameraXStepper)
			{
				character.cameraPosition[0] = positionCameraXStepper.value;
				updatePointerPos();
				unsavedProgress = true;
			}
			else if(sender == positionCameraYStepper)
			{
				character.cameraPosition[1] = positionCameraYStepper.value;
				updatePointerPos();
				unsavedProgress = true;
			}
			else if(sender == healthColorStepperR)
			{
				character.healthColorArray[0] = Math.round(healthColorStepperR.value);
				updateHealthBar();
				unsavedProgress = true;
			}
			else if(sender == healthColorStepperG)
			{
				character.healthColorArray[1] = Math.round(healthColorStepperG.value);
				updateHealthBar();
				unsavedProgress = true;
			}
			else if(sender == healthColorStepperB)
			{
				character.healthColorArray[2] = Math.round(healthColorStepperB.value);
				updateHealthBar();
				unsavedProgress = true;
			}
		}
	}

	function reloadCharacterImage()
	{
		var lastAnim:String = character.getAnimationName();
		var anims:Array<AnimArray> = character.animationsArray.copy();

		character.atlas = FlxDestroyUtil.destroy(character.atlas);
		character.isAnimateAtlas = false;
		character.color = FlxColor.WHITE;
		character.alpha = 1;

		if (character.imageFile == 'characters/gf/atlases/bfNew')
		{
			var legacyPath:String = Paths.getPath('images/' + character.imageFile + '/Animation.json', TEXT);
			#if MODS_ALLOWED
			if (!FileSystem.exists(legacyPath))
			#else
			if (!Paths.fileExists('images/' + character.imageFile + '/Animation.json', TEXT))
			#end
				character.imageFile = 'characters/bfNew';
		}

		var animToFind:String = Paths.getPath('images/' + character.imageFile + '/Animation.json', TEXT);
		if(#if MODS_ALLOWED FileSystem.exists(animToFind) #else Paths.fileExists('images/' + character.imageFile + '/Animation.json', TEXT) #end)
		{
			character.atlas = new FlxAnimate();
			character.atlas.showPivot = false;
			try
			{
				Paths.loadAnimateAtlas(character.atlas, character.imageFile);
			}
			catch(e:Dynamic)
			{
				FlxG.log.warn('Could not load atlas ${character.imageFile}: $e');
			}
			character.isAnimateAtlas = true;
		}
		else
		{
			character.frames = Paths.getMultiAtlas(character.imageFile.split(','));
		}

		for (anim in anims) {
			var animAnim = '' + anim.anim;
			var animName = '' + anim.name;
			var animFps:Int = anim.fps;
			var animLoop = !!anim.loop; //Bruh
			var animIndices:Array<Int> = anim.indices;
			addAnimation(animAnim, animName, animFps, animLoop, animIndices);
		}

		if(anims.length > 0)
		{
			if(lastAnim != '') character.playAnim(lastAnim, true);
			else character.dance();
		}
	}

	function reloadCharacterOptions() {
		if(UI_characterbox == null) return;

		check_player.checked = character.isPlayer;
		imageInputText.text = character.imageFile;
		healthIconInputText.text = character.healthIcon;
		vocalsInputText.text = character.vocalsFile != null ? character.vocalsFile : '';
		singDurationStepper.value = character.singDuration;
		scaleStepper.value = character.jsonScale;
		flipXCheckBox.checked = character.originalFlipX;
		noAntialiasingCheckBox.checked = character.noAntialiasing;
		positionXStepper.value = character.positionArray[0];
		positionYStepper.value = character.positionArray[1];
		positionCameraXStepper.value = character.cameraPosition[0];
		positionCameraYStepper.value = character.cameraPosition[1];
		reloadAnimationDropDown();
		updateHealthBar();
	}

	var holdingArrowsTime:Float = 0;
	var holdingArrowsElapsed:Float = 0;
	var holdingFrameTime:Float = 0;
	var holdingFrameElapsed:Float = 0;
	var undoOffsets:Array<Float> = null;

	function handleMiuixCardDragging(elapsed:Float)
	{
		lastClickTimer += elapsed;
		var mousePos:FlxPoint = FlxG.mouse.getPositionInCameraView(camHUD);
		var mx:Float = mousePos.x;
		var my:Float = mousePos.y;

		// Sync if PsychUIBox was dragged by its tabs
		if (UI_box != null && (UI_box.x != lastSettingsBoxPos.x || UI_box.y != lastSettingsBoxPos.y))
		{
			lastSettingsBoxPos.set(UI_box.x, UI_box.y);
			syncSettingsCardPosition();
		}
		if (UI_characterbox != null && (UI_characterbox.x != lastCharBoxPos.x || UI_characterbox.y != lastCharBoxPos.y))
		{
			lastCharBoxPos.set(UI_characterbox.x, UI_characterbox.y);
			syncCharCardPosition();
		}

		if (FlxG.mouse.justPressed)
		{
			var onAnimCollapseBtn:Bool = (btnCollapseAnimCard != null && btnCollapseAnimCard.visible && isPointInRect(mx, my, btnCollapseAnimCard.x, btnCollapseAnimCard.y, 26, 24));
			var onSettingsCollapseBtn:Bool = (btnCollapseSettingsCard != null && btnCollapseSettingsCard.visible && isPointInRect(mx, my, btnCollapseSettingsCard.x, btnCollapseSettingsCard.y, 26, 22));
			var onCharCollapseBtn:Bool = (btnCollapseCharCard != null && btnCollapseCharCard.visible && isPointInRect(mx, my, btnCollapseCharCard.x, btnCollapseCharCard.y, 26, 22));
			var onHealthCollapseBtn:Bool = (btnCollapseHealthCard != null && btnCollapseHealthCard.visible && isPointInRect(mx, my, btnCollapseHealthCard.x, btnCollapseHealthCard.y, 26, 22));

			var onAnimHeader:Bool = (!onAnimCollapseBtn && animCardHeader != null && animCardHeader.visible && isPointInRect(mx, my, animCardHeader.x, animCardHeader.y, 285, 32));
			var onSettingsHeader:Bool = (!onSettingsCollapseBtn && settingsCardHeader != null && settingsCardHeader.visible && isPointInRect(mx, my, settingsCardHeader.x, settingsCardHeader.y, RIGHT_CARD_W, 30));
			var onCharHeader:Bool = (!onCharCollapseBtn && charCardHeader != null && charCardHeader.visible && isPointInRect(mx, my, charCardHeader.x, charCardHeader.y, RIGHT_CARD_W, 30));
			var onHealthHeader:Bool = (!onHealthCollapseBtn && healthCardHeader != null && healthCardHeader.visible && isPointInRect(mx, my, healthCardHeader.x, healthCardHeader.y, 640, 30));

			if (true)
			{
				lastClickTimer = 0;
				lastClickX = mx;
				lastClickY = my;

				if (onAnimHeader)
				{
					draggingAnimCard = true;
					dragAnimOffset.set(mx - animCardX, my - animCardY);
				}
				else if (onSettingsHeader && UI_box != null)
				{
					draggingSettingsCard = true;
					dragSettingsOffset.set(mx - UI_box.x, my - UI_box.y);
				}
				else if (onCharHeader && UI_characterbox != null)
				{
					draggingCharCard = true;
					dragCharOffset.set(mx - UI_characterbox.x, my - UI_characterbox.y);
				}
				else if (onHealthHeader)
				{
					draggingHealthCard = true;
					dragHealthOffset.set(mx - healthCardX, my - healthCardY);
				}
			}
		}

		if (FlxG.mouse.pressed)
		{
			if (FlxG.mouse.justMoved)
			{
				if (draggingAnimCard)
				{
					var nx = FlxMath.bound(mx - dragAnimOffset.x, 0, FlxG.width - 285);
					var ny = FlxMath.bound(my - dragAnimOffset.y, 48, FlxG.height - 40);
					if (nx != animCardX || ny != animCardY)
					{
						animCardX = nx;
						animCardY = ny;
						syncAnimCardPosition();
					}
				}
				if (draggingSettingsCard && UI_box != null)
				{
					var nx = FlxMath.bound(mx - dragSettingsOffset.x, 0, FlxG.width - RIGHT_CARD_W);
					var ny = FlxMath.bound(my - dragSettingsOffset.y, 78, FlxG.height - 40);
					if (nx != UI_box.x || ny != UI_box.y)
					{
						UI_box.setPosition(nx, ny);
						lastSettingsBoxPos.set(UI_box.x, UI_box.y);
						syncSettingsCardPosition();
					}
				}
				if (draggingCharCard && UI_characterbox != null)
				{
					var nx = FlxMath.bound(mx - dragCharOffset.x, 0, FlxG.width - RIGHT_CARD_W);
					var ny = FlxMath.bound(my - dragCharOffset.y, 78, FlxG.height - 40);
					if (nx != UI_characterbox.x || ny != UI_characterbox.y)
					{
						UI_characterbox.setPosition(nx, ny);
						lastCharBoxPos.set(UI_characterbox.x, UI_characterbox.y);
						syncCharCardPosition();
					}
				}
				if (draggingHealthCard)
				{
					var nx = FlxMath.bound(mx - dragHealthOffset.x, 0, FlxG.width - 640);
					var ny = FlxMath.bound(my - dragHealthOffset.y, 48, FlxG.height - 40);
					if (nx != healthCardX || ny != healthCardY)
					{
						healthCardX = nx;
						healthCardY = ny;
						syncHealthCardPosition();
					}
				}
			}
		}
		else
		{
			draggingAnimCard = false;
			draggingSettingsCard = false;
			draggingCharCard = false;
			draggingHealthCard = false;
		}

		var isDraggingAnyCard = (draggingAnimCard || draggingSettingsCard || draggingCharCard || draggingHealthCard);
		if (UI_box != null) UI_box.active = (!isDraggingAnyCard && !settingsCardCollapsed && !allHudCollapsed);
		if (UI_characterbox != null) UI_characterbox.active = (!isDraggingAnyCard && !charCardCollapsed && !allHudCollapsed);

		mousePos.put();
	}

	override function update(elapsed:Float)
	{
		handleMiuixCardDragging(elapsed);

		super.update(elapsed);

		if(PsychUIInputText.focusOn != null)
		{
			ClientPrefs.toggleVolumeKeys(false);
			return;
		}
		ClientPrefs.toggleVolumeKeys(true);

		if (FlxG.keys.justPressed.TAB)
		{
			toggleAllHudCollapse();
		}

		var shiftMult:Float = 1;
		var ctrlMult:Float = 1;
		var shiftMultBig:Float = 1;
		if(FlxG.keys.pressed.SHIFT #if mobile || mobileShiftMode #end)
		{
			shiftMult = 4;
			shiftMultBig = 10;
		}
		if(FlxG.keys.pressed.CONTROL) ctrlMult = 0.25;

		#if mobile
		for (i in 0...4) mobileDirPrev[i] = mobileDirHeld[i];
		mobileDirHeld[0] = isMobileBtnHeld(mobileBtnLeft);
		mobileDirHeld[1] = isMobileBtnHeld(mobileBtnRight);
		mobileDirHeld[2] = isMobileBtnHeld(mobileBtnUp);
		mobileDirHeld[3] = isMobileBtnHeld(mobileBtnDown);
		for (i in 0...2) mobileFrmPrev[i] = mobileFrmHeld[i];
		mobileFrmHeld[0] = isMobileBtnHeld(mobileBtnFrmPrev);
		mobileFrmHeld[1] = isMobileBtnHeld(mobileBtnFrmNext);
		var mZoomIn:Bool = isMobileBtnHeld(mobileBtnZoomIn);
		var mZoomOut:Bool = isMobileBtnHeld(mobileBtnZoomOut);
		#end

		// CAMERA CONTROLS
		if (FlxG.keys.pressed.J #if mobile || (mobileCamMode && mobileDirHeld[0]) #end) FlxG.camera.scroll.x -= elapsed * 500 * shiftMult * ctrlMult;
		if (FlxG.keys.pressed.K #if mobile || (mobileCamMode && mobileDirHeld[3]) #end) FlxG.camera.scroll.y += elapsed * 500 * shiftMult * ctrlMult;
		if (FlxG.keys.pressed.L #if mobile || (mobileCamMode && mobileDirHeld[1]) #end) FlxG.camera.scroll.x += elapsed * 500 * shiftMult * ctrlMult;
		if (FlxG.keys.pressed.I #if mobile || (mobileCamMode && mobileDirHeld[2]) #end) FlxG.camera.scroll.y -= elapsed * 500 * shiftMult * ctrlMult;

		var lastZoom = FlxG.camera.zoom;
		if(FlxG.keys.justPressed.R && !FlxG.keys.pressed.CONTROL) FlxG.camera.zoom = 1;
		else if ((FlxG.keys.pressed.E #if mobile || mZoomIn #end) && FlxG.camera.zoom < 3) {
			FlxG.camera.zoom += elapsed * FlxG.camera.zoom * shiftMult * ctrlMult;
			if(FlxG.camera.zoom > 3) FlxG.camera.zoom = 3;
		}
		else if ((FlxG.keys.pressed.Q #if mobile || mZoomOut #end) && FlxG.camera.zoom > 0.1) {
			FlxG.camera.zoom -= elapsed * FlxG.camera.zoom * shiftMult * ctrlMult;
			if(FlxG.camera.zoom < 0.1) FlxG.camera.zoom = 0.1;
		}

		if(lastZoom != FlxG.camera.zoom) cameraZoomText.text = 'Zoom: ' + FlxMath.roundDecimal(FlxG.camera.zoom, 2) + 'x';

		// CHARACTER CONTROLS
		var changedAnim = false;
		if(anims.length > 1)
		{
			if((FlxG.keys.justPressed.W #if mobile || mobileAnimDelta < 0 #end) && (changedAnim = true)) curAnim--;
			else if((FlxG.keys.justPressed.S #if mobile || mobileAnimDelta > 0 #end) && (changedAnim = true)) curAnim++;
			#if mobile
			mobileAnimDelta = 0;
			#end

			if(changedAnim)
			{
				undoOffsets = null;
				curAnim = FlxMath.wrap(curAnim, 0, anims.length-1);
				character.playAnim(anims[curAnim].anim, true);
				updateText();
			}
		}

		var changedOffset = false;
		var moveKeysP = [
			FlxG.keys.justPressed.LEFT #if mobile || (!mobileCamMode && mobileDirHeld[0] && !mobileDirPrev[0]) #end,
			FlxG.keys.justPressed.RIGHT #if mobile || (!mobileCamMode && mobileDirHeld[1] && !mobileDirPrev[1]) #end,
			FlxG.keys.justPressed.UP #if mobile || (!mobileCamMode && mobileDirHeld[2] && !mobileDirPrev[2]) #end,
			FlxG.keys.justPressed.DOWN #if mobile || (!mobileCamMode && mobileDirHeld[3] && !mobileDirPrev[3]) #end
		];
		var moveKeys = [
			FlxG.keys.pressed.LEFT #if mobile || (!mobileCamMode && mobileDirHeld[0]) #end,
			FlxG.keys.pressed.RIGHT #if mobile || (!mobileCamMode && mobileDirHeld[1]) #end,
			FlxG.keys.pressed.UP #if mobile || (!mobileCamMode && mobileDirHeld[2]) #end,
			FlxG.keys.pressed.DOWN #if mobile || (!mobileCamMode && mobileDirHeld[3]) #end
		];
		if(moveKeysP.contains(true))
		{
			character.offset.x += ((moveKeysP[0] ? 1 : 0) - (moveKeysP[1] ? 1 : 0)) * shiftMultBig;
			character.offset.y += ((moveKeysP[2] ? 1 : 0) - (moveKeysP[3] ? 1 : 0)) * shiftMultBig;
			changedOffset = true;
		}

		if(moveKeys.contains(true))
		{
			holdingArrowsTime += elapsed;
			if(holdingArrowsTime > 0.6)
			{
				holdingArrowsElapsed += elapsed;
				while(holdingArrowsElapsed > (1/60))
				{
					character.offset.x += ((moveKeys[0] ? 1 : 0) - (moveKeys[1] ? 1 : 0)) * shiftMultBig;
					character.offset.y += ((moveKeys[2] ? 1 : 0) - (moveKeys[3] ? 1 : 0)) * shiftMultBig;
					holdingArrowsElapsed -= (1/60);
					changedOffset = true;
				}
			}
		}
		else holdingArrowsTime = 0;

		if(FlxG.mouse.pressedRight && (FlxG.mouse.deltaScreenX != 0 || FlxG.mouse.deltaScreenY != 0))
		{
			character.offset.x -= FlxG.mouse.deltaScreenX;
			character.offset.y -= FlxG.mouse.deltaScreenY;
			changedOffset = true;
		}

		if(FlxG.keys.pressed.CONTROL #if mobile || mobileResetOffsetPressed || mobileUndoOffsetPressed #end)
		{
			if(FlxG.keys.pressed.CONTROL && FlxG.keys.justPressed.C)
			{
				copiedOffset[0] = character.offset.x;
				copiedOffset[1] = character.offset.y;
				changedOffset = true;
			}
			else if(FlxG.keys.pressed.CONTROL && FlxG.keys.justPressed.V)
			{
				undoOffsets = [character.offset.x, character.offset.y];
				character.offset.x = copiedOffset[0];
				character.offset.y = copiedOffset[1];
				changedOffset = true;
			}
			else if((FlxG.keys.pressed.CONTROL && FlxG.keys.justPressed.R) #if mobile || mobileResetOffsetPressed #end)
			{
				undoOffsets = [character.offset.x, character.offset.y];
				character.offset.set(0, 0);
				changedOffset = true;
			}
			else if(((FlxG.keys.pressed.CONTROL && FlxG.keys.justPressed.Z) #if mobile || mobileUndoOffsetPressed #end) && undoOffsets != null)
			{
				character.offset.x = undoOffsets[0];
				character.offset.y = undoOffsets[1];
				changedOffset = true;
			}
			#if mobile
			mobileResetOffsetPressed = false;
			mobileUndoOffsetPressed = false;
			#end
		}

		var anim = anims[curAnim];
		if(changedOffset && anim != null && anim.offsets != null)
		{
			anim.offsets[0] = Std.int(character.offset.x);
			anim.offsets[1] = Std.int(character.offset.y);

			character.addOffset(anim.anim, character.offset.x, character.offset.y);
			updateText();
		}

		var txt = 'ERROR: No Animation Found';
		var clr = FlxColor.RED;
		if(!character.isAnimationNull())
		{
			if(FlxG.keys.pressed.A || FlxG.keys.pressed.D #if mobile || mobileFrmHeld[0] || mobileFrmHeld[1] #end)
			{
				holdingFrameTime += elapsed;
				if(holdingFrameTime > 0.5) holdingFrameElapsed += elapsed;
			}
			else holdingFrameTime = 0;

			if(FlxG.keys.justPressed.SPACE #if mobile || mobileReplayPressed #end)
			{
				character.playAnim(character.getAnimationName(), true);
				#if mobile
				mobileReplayPressed = false;
				#end
			}

			var frames = -1;
			var length = -1;
			if(!character.isAnimateAtlas && character.animation.curAnim != null)
			{
				frames = character.animation.curAnim.curFrame;
				length = character.animation.curAnim.numFrames;
			}
			else if(character.isAnimateAtlas && character.atlas.anim != null)
			{
				frames = character.atlas.anim.curFrame;
				length = character.atlas.anim.length;
			}

			if(length >= 0)
			{
				var frmPrevJust:Bool = FlxG.keys.justPressed.A #if mobile || (mobileFrmHeld[0] && !mobileFrmPrev[0]) #end;
				var frmNextJust:Bool = FlxG.keys.justPressed.D #if mobile || (mobileFrmHeld[1] && !mobileFrmPrev[1]) #end;
				var frmPrevHeld:Bool = FlxG.keys.pressed.A #if mobile || mobileFrmHeld[0] #end;
				if(frmPrevJust || frmNextJust || holdingFrameTime > 0.5)
				{
					var isLeft = false;
					if((holdingFrameTime > 0.5 && frmPrevHeld) || frmPrevJust) isLeft = true;
					character.animPaused = true;
	
					if(holdingFrameTime <= 0.5 || holdingFrameElapsed > 0.1)
					{
						frames = FlxMath.wrap(frames + Std.int(isLeft ? -shiftMult : shiftMult), 0, length-1);
						if(!character.isAnimateAtlas) character.animation.curAnim.curFrame = frames;
						else character.atlas.anim.curFrame = frames;
						holdingFrameElapsed -= 0.1;
					}
				}
	
				txt = 'Frames: ( $frames / ${length-1} )';
				//if(character.animation.curAnim.paused) txt += ' - PAUSED';
				clr = FlxColor.WHITE;
			}
		}
		if(txt != frameAdvanceText.text) frameAdvanceText.text = txt;
		if(frameAdvanceText.color != clr) frameAdvanceText.color = clr;

		// OTHER CONTROLS
		if(FlxG.keys.justPressed.F12)
			silhouettes.visible = !silhouettes.visible;

		if(FlxG.keys.justPressed.F1 || (helpBg.visible && (FlxG.keys.justPressed.ESCAPE || controls.BACK)))
		{
			helpBg.visible = !helpBg.visible;
			helpTexts.visible = helpBg.visible;
		}
		else if(FlxG.keys.justPressed.ESCAPE || controls.BACK)
		{
			if(!_goToPlayState)
			{
				if(!unsavedProgress)
				{
					MusicBeatState.switchState(new states.editors.MasterEditorMenu());
					FlxG.sound.playMusic(Paths.music('freakyMenu'));
				}
				else openSubState(new ExitConfirmationPrompt());
			}
			else
			{
				FlxG.mouse.visible = false;
				MusicBeatState.switchState(new PlayState());
			}
			return;
		}
	}

	final assetFolder = 'week1';  //load from assets/week1/
	inline function loadBG()
	{
		var lastLoaded = Paths.currentLevel;
		Paths.currentLevel = assetFolder;

		/////////////
		// bg data //
		/////////////
		#if !BASE_GAME_FILES
		camEditor.bgColor = 0xFF666666;
		#else
		var bg = new BGSprite('stageback', -600, -200, 0.9, 0.9);
		add(bg);

		var stageFront = new BGSprite('stagefront', -650, 600, 0.9, 0.9);
		stageFront.setGraphicSize(Std.int(stageFront.width * 1.1));
		stageFront.updateHitbox();
		add(stageFront);
		#end

		dadPosition.set(100, 100);
		bfPosition.set(770, 100);
		/////////////

		Paths.currentLevel = lastLoaded;
	}

	inline function updatePointerPos(?snap:Bool = true)
	{
		if(character == null || cameraFollowPointer == null) return;

		var offX:Float = 0;
		var offY:Float = 0;
		if(!character.isPlayer)
		{
			offX = character.getMidpoint().x + 150 + character.cameraPosition[0];
			offY = character.getMidpoint().y - 100 + character.cameraPosition[1];
		}
		else
		{
			offX = character.getMidpoint().x - 100 - character.cameraPosition[0];
			offY = character.getMidpoint().y - 100 + character.cameraPosition[1];
		}
		cameraFollowPointer.setPosition(offX, offY);

		if(snap)
		{
			FlxG.camera.scroll.x = cameraFollowPointer.getMidpoint().x - FlxG.width/2;
			FlxG.camera.scroll.y = cameraFollowPointer.getMidpoint().y - FlxG.height/2;
		}
	}

	inline function updateHealthBar()
	{
		healthColorStepperR.value = character.healthColorArray[0];
		healthColorStepperG.value = character.healthColorArray[1];
		healthColorStepperB.value = character.healthColorArray[2];
		healthBar.leftBar.color = healthBar.rightBar.color = FlxColor.fromRGB(character.healthColorArray[0], character.healthColorArray[1], character.healthColorArray[2]);
		healthIcon.changeIcon(character.healthIcon, false);
		updatePresence();
	}

	inline function updatePresence() {
		#if DISCORD_ALLOWED
		// Updating Discord Rich Presence
		DiscordClient.changePresence("Character Editor", "Character: " + _char, healthIcon.getCharacter());
		#end
	}

	inline function reloadAnimList()
	{
		anims = character.animationsArray;
		if(anims.length > 0) character.playAnim(anims[0].anim, true);
		curAnim = 0;

		updateText();
		if(animationDropDown != null) reloadAnimationDropDown();
	}

	inline function updateText()
	{
		animsTxt.removeFormat(selectedFormat);

		var intendText = '';
		for (num => anim in anims)
		{
			if(num > 0) intendText += '\n';

			if(num == curAnim)
			{
				var n:Int = intendText.length;
				intendText += "> " + anim.anim + "  " + anim.offsets;
				animsTxt.addFormat(selectedFormat, n, intendText.length);
			}
			else intendText += "  " + anim.anim + "  " + anim.offsets;
		}
		animsTxt.text = intendText;
	}

	inline function updateCharacterPositions()
	{
		if((character != null && !character.isPlayer) || (character == null && predictCharacterIsNotPlayer(_char))) character.setPosition(dadPosition.x, dadPosition.y);
		else character.setPosition(bfPosition.x, bfPosition.y);

		if (character != null && character.isVSliceChar)
		{
			var feetOff:FlxPoint = character.getVSliceFeetOffset();
			character.x -= feetOff.x;
			character.y -= feetOff.y;
			feetOff.put();
		}
		else
		{
			character.x += character.positionArray[0];
			character.y += character.positionArray[1];
		}
		updatePointerPos(false);
	}

	inline function predictCharacterIsNotPlayer(name:String)
	{
		return (name != 'bf' && !name.startsWith('bf-') && !name.startsWith('bfNew') && !name.endsWith('-player') && !name.endsWith('-playable') && !name.endsWith('-dead')) ||
				name.endsWith('-opponent') || name.startsWith('gf-') || name.endsWith('-gf') || name == 'gf';
	}

	function addAnimation(anim:String, name:String, fps:Float, loop:Bool, indices:Array<Int>)
	{
		if(!character.isAnimateAtlas)
		{
			if(indices != null && indices.length > 0)
				character.animation.addByIndices(anim, name, indices, "", fps, loop);
			else
				character.animation.addByPrefix(anim, name, fps, loop);
		}
		else
		{
			if(indices != null && indices.length > 0)
				character.atlas.anim.addBySymbolIndices(anim, name, indices, fps, loop);
			else
				character.atlas.anim.addBySymbol(anim, name, fps, loop);
		}

		if(!character.hasAnimation(anim))
			character.addOffset(anim, 0, 0);
	}

	inline function newAnim(anim:String, name:String):AnimArray
	{
		return {
			offsets: [0, 0],
			loop: false,
			fps: 24,
			anim: anim,
			indices: [],
			name: name
		};
	}

	function stripTrailingFrameDigits(frameName:String):String
	{
		if (frameName == null) return '';
		var len:Int = frameName.length;
		var digits = 0;
		while (len > 0 && digits < 4)
		{
			var code:Int = frameName.charCodeAt(len - 1);
			if (code >= 48 && code <= 57) // '0'..'9'
			{
				len--;
				digits++;
			}
			else break;
		}
		return (digits > 0) ? frameName.substr(0, len) : frameName;
	}

	function hasAnyValidXMLAnimation():Bool
	{
		if (character == null || character.isAnimateAtlas || character.frames == null || character.frames.frames == null)
			return true;
		if (character.animationsArray == null || character.animationsArray.length == 0)
			return false;

		for (anim in character.animationsArray)
		{
			if (anim == null || anim.name == null || anim.name.length == 0) continue;
			var checkPrefix:String = anim.name;
			var checkPrefixNoZero:String = checkPrefix.endsWith('0') ? checkPrefix.substr(0, checkPrefix.length - 1) : checkPrefix;
			for (frame in character.frames.frames)
			{
				if (frame != null && frame.name != null && (frame.name.startsWith(checkPrefix) || frame.name.startsWith(checkPrefixNoZero)))
					return true;
			}
		}
		return false;
	}

	function guessStandardAnimName(rawPrefix:String):String
	{
		var clean = rawPrefix.trim();
		// Strip common Adobe Animate suffix " instance 1" for clean naming
		var lowClean = clean.toLowerCase();
		var instIdx:Int = lowClean.lastIndexOf(' instance ');
		if (instIdx > 0)
			clean = clean.substr(0, instIdx).trim();

		var low = clean.toLowerCase();
		if (low.contains('danceleft') || low.contains('dance left') || low.contains('dance_left')) return 'danceLeft';
		if (low.contains('danceright') || low.contains('dance right') || low.contains('dance_right')) return 'danceRight';
		if (low.contains('firstdeath') || low.contains('first death') || low.contains('dies')) return 'firstDeath';
		if (low.contains('deathloop') || low.contains('death loop') || low.contains('dead loop')) return 'deathLoop';
		if (low.contains('deathconfirm') || low.contains('death confirm') || low.contains('dead confirm')) return 'deathConfirm';

		var isMiss:Bool = low.contains('miss');
		var isAlt:Bool = low.contains('alt');

		if (low.contains('left')) return isMiss ? 'singLEFTmiss' : (isAlt ? 'singLEFT-alt' : 'singLEFT');
		if (low.contains('down')) return isMiss ? 'singDOWNmiss' : (isAlt ? 'singDOWN-alt' : 'singDOWN');
		if (low.contains('up')) return isMiss ? 'singUPmiss' : (isAlt ? 'singUP-alt' : 'singUP');
		if (low.contains('right')) return isMiss ? 'singRIGHTmiss' : (isAlt ? 'singRIGHT-alt' : 'singRIGHT');

		if (low.contains('idle') || low.contains('dance') || low.contains('bop')) return isAlt ? 'idle-alt' : 'idle';
		if (low.contains('hey') || low.contains('cheer') || low.contains('yeah')) return 'hey';
		if (low.contains('scared') || low.contains('fear') || low.contains('shaking')) return 'scared';
		if (low.contains('dodge')) return 'dodge';
		if (low.contains('attack') && (low.contains('pre') || low.contains('prep'))) return 'pre-attack';
		if (low.contains('attack') || low.contains('shoot') || low.contains('slash')) return 'attack';
		if (low.contains('hurt') || low.contains('hit') || low.contains('damage')) return 'hurt';

		return clean;
	}

	function autoDetectXMLAnimations()
	{
		if (character == null || character.isAnimateAtlas || character.frames == null || character.frames.frames == null)
			return;

		// collect all unique raw prefixes in XML order
		var rawPrefixes:Array<String> = [];
		var hasZeroFrameMap:Map<String, Bool> = new Map<String, Bool>();

		for (frame in character.frames.frames)
		{
			if (frame == null || frame.name == null) continue;
			var raw:String = stripTrailingFrameDigits(frame.name);
			if (raw.length == 0) continue;

			if (!rawPrefixes.contains(raw))
				rawPrefixes.push(raw);

			var remainder = frame.name.substr(raw.length);
			if (remainder.startsWith('0'))
				hasZeroFrameMap.set(raw, true);
		}

		if (rawPrefixes.length == 0) return;

		// compute safe prefix for addByPrefix
		var safePrefixMap:Map<String, String> = new Map<String, String>();
		for (p in rawPrefixes)
		{
			var needsZero = false;
			for (other in rawPrefixes)
			{
				if (other != p && other.startsWith(p))
				{
					needsZero = true;
					break;
				}
			}
			if (needsZero && hasZeroFrameMap.get(p) == true)
				safePrefixMap.set(p, p + '0');
			else
				safePrefixMap.set(p, p);
		}

		// protect all valid existing animations untouched
		var usedRawPrefixes:Array<String> = [];
		var validExistingAnims:Array<AnimArray> = [];

		for (anim in character.animationsArray.copy())
		{
			if (anim == null || anim.name == null || anim.name.length == 0) continue;

			var checkPrefix:String = anim.name;
			var checkPrefixNoZero:String = checkPrefix.endsWith('0') ? checkPrefix.substr(0, checkPrefix.length - 1) : checkPrefix;

			// Check if ANY frame in the XML actually matches this existing animation
			var existsInXML = false;
			for (frame in character.frames.frames)
			{
				if (frame != null && frame.name != null && (frame.name.startsWith(checkPrefix) || frame.name.startsWith(checkPrefixNoZero)))
				{
					existsInXML = true;
					break;
				}
			}

			if (existsInXML)
			{
				// existing animation is valid in this XML keep it intact
				validExistingAnims.push(anim);

				// Mark all rawPrefixes covered by this existing animation as used
				for (p in rawPrefixes)
				{
					var safeP:String = safePrefixMap.get(p);
					if (p == checkPrefix || p == checkPrefixNoZero || safeP == checkPrefix)
					{
						if (!usedRawPrefixes.contains(p))
							usedRawPrefixes.push(p);
					}
					else if (p.startsWith(checkPrefixNoZero))
					{
						// e.g. anim.name is "BF idle dance" and XML prefix is "BF idle dance instance 1"
						// only mark it as covered if p isn't a separate longer animation
						if (!checkPrefix.endsWith('0'))
						{
							if (!usedRawPrefixes.contains(p))
								usedRawPrefixes.push(p);
						}
					}
				}
			}
			else
			{
				// old prefix from a previous character/template doesn't exist at all in this XML
				if (character.hasAnimation(anim.anim))
				{
					character.animation.remove(anim.anim);
					character.animOffsets.remove(anim.anim);
				}
			}
		}

		var hadValidExisting = (validExistingAnims.length > 0);
		character.animationsArray = validExistingAnims;

		// add all unused prefixes from the XML
		for (p in rawPrefixes)
		{
			if (usedRawPrefixes.contains(p)) continue;

			var safePrefix:String = safePrefixMap.get(p);
			var baseAnimName:String = guessStandardAnimName(p);
			var finalAnimName:String = baseAnimName;

			// Ensure unique animation name if standard name is already taken
			var existsAlready = function(checkName:String):Bool {
				for (a in character.animationsArray)
					if (a.anim == checkName) return true;
				return false;
			};

			if (existsAlready(finalAnimName))
			{
				if (!finalAnimName.endsWith('-alt') && !existsAlready(finalAnimName + '-alt'))
				{
					finalAnimName = finalAnimName + '-alt';
				}
				else
				{
					var cleanRaw = p.trim();
					if (!existsAlready(cleanRaw))
						finalAnimName = cleanRaw;
					else
					{
						var suffixNum = 2;
						while (existsAlready(baseAnimName + '_' + suffixNum))
							suffixNum++;
						finalAnimName = baseAnimName + '_' + suffixNum;
					}
				}
			}

			var addedAnim:AnimArray = newAnim(finalAnimName, safePrefix);
			if (finalAnimName == 'deathLoop' || finalAnimName == 'scared')
				addedAnim.loop = true;

			addAnimation(addedAnim.anim, addedAnim.name, addedAnim.fps, addedAnim.loop, addedAnim.indices);
			character.animationsArray.push(addedAnim);
			usedRawPrefixes.push(p);
		}

		// only sort animations if this was a brand-new character replacement
		if (!hadValidExisting)
		{
			var priorityOrder:Array<String> = [
				'idle', 'danceLeft', 'danceRight',
				'singLEFT', 'singDOWN', 'singUP', 'singRIGHT',
				'singLEFTmiss', 'singDOWNmiss', 'singUPmiss', 'singRIGHTmiss',
				'singLEFT-alt', 'singDOWN-alt', 'singUP-alt', 'singRIGHT-alt',
				'idle-alt', 'hey', 'scared',
				'firstDeath', 'deathLoop', 'deathConfirm'
			];
			character.animationsArray.sort(function(a:AnimArray, b:AnimArray):Int {
				var ia:Int = priorityOrder.indexOf(a.anim);
				var ib:Int = priorityOrder.indexOf(b.anim);
				if (ia == -1) ia = 999;
				if (ib == -1) ib = 999;
				if (ia != ib) return ia - ib;
				return 0;
			});
		}

		// Re-register all animations on character and preserve their exact saved offsets
		for (anim in character.animationsArray)
		{
			addAnimation(anim.anim, anim.name, anim.fps, anim.loop, anim.indices);
			if (anim.offsets != null && anim.offsets.length >= 2)
				character.addOffset(anim.anim, anim.offsets[0], anim.offsets[1]);
		}

		unsavedProgress = true;
		reloadAnimList();
		if (anims.length > 0 && animationDropDown != null)
		{
			animationDropDown.selectedLabel = anims[0].anim;
			animationInputText.text = anims[0].anim;
			animationNameInputText.text = anims[0].name;
			animationLoopCheckBox.checked = anims[0].loop;
			animationFramerate.value = anims[0].fps;
			animationIndicesInputText.text = anims[0].indices.toString().substr(1, anims[0].indices.toString().length - 2);
		}
		FlxG.sound.play(Paths.sound('confirmMenu'), 0.6);
	}

	var characterList:Array<String> = [];
	function reloadCharacterDropDown() {
		characterList = Mods.mergeAllTextsNamed('data/characterList.txt');
		#if MODS_ALLOWED
		characterList = characterList.filter((name:String) -> Paths.anyExists(Paths.getPath('characters/$name.json', TEXT)));
		#end
		var foldersToCheck:Array<String> = Mods.directoriesWithFile(Paths.getSharedPath(), 'characters/');
		for (folder in foldersToCheck)
		{
			if (!FileSystem.exists(folder) || !FileSystem.isDirectory(folder)) continue;
			for (file in FileSystem.readDirectory(folder))
				if(file.toLowerCase().endsWith('.json'))
				{
					var charToCheck = file.substr(0, file.length - 5);
					if(!characterList.contains(charToCheck))
						characterList.push(charToCheck);
				}
		}
		for (assetId in openfl.utils.Assets.list())
		{
			if (assetId != null && assetId.toLowerCase().endsWith('.json'))
			{
				var marker:Int = assetId.indexOf('/characters/');
				if (marker != -1)
				{
					var rel = assetId.substr(marker + '/characters/'.length);
					if (rel.indexOf('/') == -1)
					{
						var charToCheck = rel.substr(0, rel.length - 5);
						if (charToCheck.length > 0 && !characterList.contains(charToCheck))
							characterList.push(charToCheck);
					}
				}
			}
		}

		if(characterList.length < 1) characterList.push('');
		charDropDown.list = characterList;
		charDropDown.selectedLabel = _char;
		styleMiuixDropDown(charDropDown);
	}

	function reloadAnimationDropDown() {
		var animList:Array<String> = [];
		for (anim in anims) animList.push(anim.anim);
		if(animList.length < 1) animList.push('NO ANIMATIONS'); //Prevents crash

		animationDropDown.list = animList;
		styleMiuixDropDown(animationDropDown);
	}

	var fileDialog:FileDialogHandler = new FileDialogHandler();

	function saveCharacter() {
		if(!fileDialog.completed) return;

		var json:Dynamic = {
			"animations": character.animationsArray,
			"image": character.imageFile,
			"scale": character.jsonScale,
			"sing_duration": character.singDuration,
			"healthicon": character.healthIcon,

			"position":	character.positionArray,
			"camera_position": character.cameraPosition,

			"flip_x": character.originalFlipX,
			"no_antialiasing": character.noAntialiasing,
			"healthbar_colors": character.healthColorArray,
			"vocals_file": character.vocalsFile,
			"_editor_isPlayer": character.isPlayer
		};

		var data:String = PsychJsonPrinter.print(json, ['offsets', 'position', 'healthbar_colors', 'camera_position', 'indices']);

		if (data.length > 0)
		{
			fileDialog.save('$_char.json', data,
				() -> FlxG.log.notice("Successfully saved file."),
				null,
				() -> FlxG.log.error("Problem saving file"));
		}
	}
}