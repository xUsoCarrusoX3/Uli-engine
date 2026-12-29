package online;

import backend.Language;
import backend.Paths;
import backend.ui.MiuixUI;
import backend.ui.MiuixUI.MiuixButton;
import flixel.FlxCamera;
import flixel.FlxG;
import flixel.FlxSprite;
import flixel.graphics.FlxGraphic;
import flixel.group.FlxGroup;
import flixel.input.keyboard.FlxKey;
import flixel.text.FlxText;
import flixel.util.FlxColor;
import objects.Character;
import openfl.display.BitmapData;
import openfl.display.CapsStyle;
import openfl.display.JointStyle;
import openfl.display.LineScaleMode;
import openfl.display.Shape;

using StringTools;

typedef OnlineEmoteDef =
{
	var anim:String;
	var label:String;
	var color:Int;
	var iconKind:String; // 'star' | 'cheer' | 'laugh' | 'music' | 'dodge' | 'attack' | 'charge' | 'shoot' | 'scream' | 'scared' | 'sad' | 'hurt' | 'idea' | 'talk' | 'block' | 'custom'
	var isCustom:Bool;
}

private typedef PresetEmoteRule =
{
	var keys:Array<String>;
	var labelEn:String;
	var labelEs:String;
	var color:Int;
	var iconKind:String;
}

class OnlineEmoteWheel extends FlxGroup
{
	public static inline final SLOTS_PER_PAGE:Int = 8;
	static inline final CANVAS_SIZE:Int = 486;
	static inline final OUTER_R:Float = 212.0;
	static inline final INNER_R:Float = 78.0;
	static inline final POP_DIST:Float = 11.0;

	// ranked from a scan of 4,161 mod characters (Psych JSON, V-Slice JSON & Codename XML)
	static final PRESET_RULES:Array<PresetEmoteRule> = [
		{keys: ['hey', 'peace'], labelEn: 'Hey!', labelEs: '¡Hey!', color: 0xFFFACC15, iconKind: 'star'},
		{keys: ['cheer', 'celebrate', 'win', 'victory'], labelEn: 'Cheer', labelEs: 'Festejar', color: 0xFF22C55E, iconKind: 'cheer'},
		{keys: ['laugh', 'risa', 'chuckle', 'giggle', 'haha', 'evil-laugh'], labelEn: 'Laugh', labelEs: 'Reír', color: 0xFFFB923C, iconKind: 'laugh'},
		{keys: ['dance', 'boogie', 'groove', 'vibe'], labelEn: 'Dance', labelEs: 'Bailar', color: 0xFFA855F7, iconKind: 'music'},
		{keys: ['dodge', 'gf dodge', 'evade', 'duck'], labelEn: 'Dodge', labelEs: 'Esquivar', color: 0xFF0EA5E9, iconKind: 'dodge'},
		{keys: ['attack', 'gf attack', 'slash', 'swing', 'kick'], labelEn: 'Attack', labelEs: 'Atacar', color: 0xFFEF4444, iconKind: 'attack'},
		{keys: ['pre-attack', 'preattack', 'gf pre attack', 'charge', 'ready'], labelEn: 'Charge', labelEs: 'Cargar', color: 0xFFF59E0B, iconKind: 'charge'},
		{keys: ['punch', 'hit-enemy', 'uppercut'], labelEn: 'Punch', labelEs: 'Golpe', color: 0xFFDC2626, iconKind: 'attack'},
		{keys: ['shoot', 'fire', 'gun', 'blast', 'cock'], labelEn: 'Shoot', labelEs: 'Disparar', color: 0xFFF97316, iconKind: 'shoot'},
		{keys: ['scream', 'roar', 'shout', 'yell', 'howl'], labelEn: 'Scream', labelEs: 'Gritar', color: 0xFFEC4899, iconKind: 'scream'},
		{keys: ['scared', 'fear', 'shake', 'shock', 'surprised'], labelEn: 'Scared', labelEs: 'Susto', color: 0xFF3B82F6, iconKind: 'scared'},
		{keys: ['sad', 'cry', 'frown', 'sigh'], labelEn: 'Sad', labelEs: 'Triste', color: 0xFF6366F1, iconKind: 'sad'},
		{keys: ['hurt', 'hit', 'gf hit', 'damage', 'ouch', 'oof', 'fallo'], labelEn: 'Hurt', labelEs: 'Daño', color: 0xFFF43F5E, iconKind: 'hurt'},
		{keys: ['bruh', 'meh', 'blink', 'stare', 'smug', 'wink'], labelEn: 'Bruh', labelEs: 'Bruh', color: 0xFF64748B, iconKind: 'talk'},
		{keys: ['idea', 'think', 'eureka'], labelEn: 'Idea!', labelEs: '¡Idea!', color: 0xFFEAB308, iconKind: 'idea'},
		{keys: ['talk', 'speak', 'dialogue', 'chat', 'snap'], labelEn: 'Talk', labelEs: 'Hablar', color: 0xFF14B8A6, iconKind: 'talk'},
		{keys: ['intro', 'wave', 'hi', 'hello', 'pose', 'taunt', 'flex'], labelEn: 'Taunt', labelEs: 'Pose', color: 0xFF10B981, iconKind: 'star'},
		{keys: ['hairblow', 'hairfall'], labelEn: 'Hair Flip', labelEs: 'Cabello', color: 0xFFE879F9, iconKind: 'dodge'},
		{keys: ['block', 'blockleft', 'blockright', 'blockup', 'blockdown', 'blockl', 'blockr', 'blocku', 'blockd', 'guard', 'parry'], labelEn: 'Block', labelEs: 'Bloquear', color: 0xFF475569, iconKind: 'block'},
		{keys: ['dodgeup', 'dodgedown', 'dodgeleft', 'dodgeright', 'dodgeu', 'dodged', 'dodgel', 'dodger'], labelEn: 'Dodge', labelEs: 'Esquivar', color: 0xFF38BDF8, iconKind: 'dodge'},
		{keys: ['fall', 'trip', 'drop', 'die', 'death'], labelEn: 'Fall', labelEs: 'Caer', color: 0xFF8B5CF6, iconKind: 'hurt'}
	];

	static final CUSTOM_PALETTE:Array<Int> = [
		0xFF277AF7, 0xFF22C55E, 0xFFF59E0B, 0xFFA855F7,
		0xFFEC4899, 0xFF06B6D4, 0xFFEF4444, 0xFF84CC16
	];

	static final NUM_KEYS:Array<FlxKey> = [ONE, TWO, THREE, FOUR, FIVE, SIX, SEVEN, EIGHT];

	static inline function isSpanish():Bool
	{
		var lang:String = (backend.ClientPrefs.data != null && backend.ClientPrefs.data.language != null)
			? backend.ClientPrefs.data.language.toLowerCase()
			: 'en-us';
		return lang.startsWith('es');
	}

	static function isCoreExcludedAnim(rawName:String):Bool
	{
		if (rawName == null) return true;
		var low = rawName.trim().toLowerCase();
		if (low.length == 0) return true;
		var compact = low.replace('_', '').replace('-', '').replace(' ', '');
		if (compact.startsWith('idle') || compact.startsWith('danceleft') || compact.startsWith('danceright'))
			return true;
		if (compact.startsWith('singleft') || compact.startsWith('singdown') || compact.startsWith('singup')
			|| compact.startsWith('singright') || compact.startsWith('singcenter') || compact.startsWith('singspace'))
			return true;
		if (compact.startsWith('firstdeath') || compact.startsWith('deathloop') || compact.startsWith('deathconfirm')
			|| compact.startsWith('gameover'))
			return true;
		if (low.endsWith('-loop') || low.endsWith('_loop') || low.endsWith(' loop') || low.endsWith('-hold') || low.endsWith('-end'))
			return true;
		return false;
	}

	public static function formatAnimDisplayLabel(rawName:String):String
	{
		if (rawName == null) return '';
		var s = rawName.trim().replace('_', ' ').replace('-', ' ');
		var sb = new StringBuf();
		for (i in 0...s.length)
		{
			var ch:String = s.charAt(i);
			var code:Int = s.charCodeAt(i);
			if (i > 0)
			{
				var prevCode:Int = s.charCodeAt(i - 1);
				var prevIsLower = (prevCode >= 97 && prevCode <= 122);
				var curIsUpper = (code >= 65 && code <= 90);
				var prevIsLetter = prevIsLower || (prevCode >= 65 && prevCode <= 90);
				var curIsDigit = (code >= 48 && code <= 57);
				if ((prevIsLower && curIsUpper) || (prevIsLetter && curIsDigit))
					sb.add(' ');
			}
			sb.add(ch);
		}
		var parts:Array<String> = [];
		for (tok in sb.toString().split(' '))
		{
			var t = tok.trim();
			if (t.length == 0) continue;
			parts.push(t.charAt(0).toUpperCase() + t.substr(1));
		}
		var joined = parts.join(' ');
		if (joined.length > 14) joined = joined.substr(0, 13) + '…';
		return joined;
	}

	static function colorForCustomName(name:String):Int
	{
		var h = 0;
		for (i in 0...name.length)
			h = (h * 31 + StringTools.fastCodeAt(name, i)) & 0x7FFFFFFF;
		return CUSTOM_PALETTE[h % CUSTOM_PALETTE.length];
	}

	public static var activeInstance:OnlineEmoteWheel = null;
	public static var activeSoloBtn:SoloEmoteButton = null;

	public static inline function isAnyOpen():Bool
	{
		return activeInstance != null && activeInstance.exists && activeInstance.isOpen;
	}

	public static function isPointOverSoloButton(sx:Float, sy:Float):Bool
	{
		if (activeSoloBtn == null || !activeSoloBtn.exists || !activeSoloBtn.visible) return false;
		return activeSoloBtn.containsScreenPoint(sx, sy);
	}

	public static function detectEmotes(ch:Character):Array<OnlineEmoteDef>
	{
		if (ch == null || ch.missingCharacter || ch.isStub) return [];

		var rawNames:Array<String> = [];
		var seenRaw:Map<String, Bool> = new Map();
		inline function addCandidate(nm:String)
		{
			if (nm == null) return;
			var clean = nm.trim();
			if (clean.length == 0) return;
			var low = clean.toLowerCase();
			if (seenRaw.exists(low)) return;
			if (isCoreExcludedAnim(clean)) return;
			if (!ch.hasAnimation(clean)) return;
			seenRaw.set(low, true);
			rawNames.push(clean);
		}

		if (ch.animationsArray != null)
		{
			for (a in ch.animationsArray)
				if (a != null) addCandidate(a.anim);
		}
		if (ch.animOffsets != null)
		{
			for (k in ch.animOffsets.keys())
				addCandidate(k);
		}
		return detectEmotesFromNames(rawNames);
	}

	public static function detectEmotesFromNames(names:Array<String>):Array<OnlineEmoteDef>
	{
		var out:Array<OnlineEmoteDef> = [];
		if (names == null || names.length == 0) return out;
		var rawNames:Array<String> = [];
		var seenRaw:Map<String, Bool> = new Map();
		for (nm in names)
		{
			if (nm == null) continue;
			var clean = nm.trim();
			if (clean.length == 0) continue;
			var low = clean.toLowerCase();
			if (seenRaw.exists(low)) continue;
			if (isCoreExcludedAnim(clean)) continue;
			seenRaw.set(low, true);
			rawNames.push(clean);
		}
		if (rawNames.length == 0) return out;

		var es:Bool = isSpanish();
		var matchedPreset:Map<String, Bool> = new Map();
		var presetOut:Array<{rank:Int, def:OnlineEmoteDef}> = [];
		var customOut:Array<OnlineEmoteDef> = [];

		for (nm in rawNames)
		{
			var low = nm.toLowerCase();
			var compact = low.replace('_', '').replace('-', '').replace(' ', '');
			var foundRank = -1;
			var foundRule:PresetEmoteRule = null;
			for (ri in 0...PRESET_RULES.length)
			{
				var rule = PRESET_RULES[ri];
				for (rk in rule.keys)
				{
					var rkCompact = rk.replace('_', '').replace('-', '').replace(' ', '');
					if (low == rk || compact == rkCompact)
					{
						foundRank = ri;
						foundRule = rule;
						break;
					}
				}
				if (foundRule != null) break;
			}
			if (foundRule != null)
			{
				var baseLbl:String = es ? foundRule.labelEs : foundRule.labelEn;
				// differentiate directional variants like dodgeUP / dodgeDOWN
				var lbl:String = baseLbl;
				if (compact.startsWith('dodge') && compact.length > 5)
					lbl = baseLbl + ' ' + compact.substr(5, 1).toUpperCase();
				else if (compact.startsWith('block') && compact.length > 5)
					lbl = baseLbl + ' ' + compact.substr(5, 1).toUpperCase();
				else if (low == 'hairfall')
					lbl = es ? 'Pelo Caer' : 'Hair Fall';
				else if (low == 'hairblow')
					lbl = es ? 'Viento' : 'Hair Blow';
				else if (low == 'die' || low == 'death')
					lbl = es ? 'K.O.' : 'K.O.';
				else if (matchedPreset.exists(baseLbl.toLowerCase()))
					lbl = formatAnimDisplayLabel(nm);
				matchedPreset.set(lbl.toLowerCase(), true);
				presetOut.push({
					rank: foundRank,
					def: {anim: nm, label: lbl, color: foundRule.color, iconKind: foundRule.iconKind, isCustom: false}
				});
			}
			else
			{
				customOut.push({
					anim: nm,
					label: formatAnimDisplayLabel(nm),
					color: colorForCustomName(low),
					iconKind: 'custom',
					isCustom: true
				});
			}
		}

		presetOut.sort(function(a, b) return a.rank != b.rank ? (a.rank - b.rank) : Reflect.compare(a.def.anim.toLowerCase(), b.def.anim.toLowerCase()));
		customOut.sort(function(a, b) return Reflect.compare(a.anim.toLowerCase(), b.anim.toLowerCase()));
		for (p in presetOut) out.push(p.def);
		for (c in customOut) out.push(c);
		return out;
	}

	public static function estimateAnimDuration(ch:Character, animName:String):Float
	{
		if (ch == null || animName == null) return 1.1;
		try
		{
			if (!ch.isAnimateAtlas && ch.animation != null)
			{
				var a = ch.animation.getByName(animName);
				if (a != null)
				{
					if (a.looped) return 2.2;
					var fps:Float = (a.frameRate > 1) ? a.frameRate : 24.0;
					var dur = (a.numFrames / fps) + 0.18;
					return Math.max(0.65, Math.min(3.6, dur));
				}
			}
		}
		catch (_:Dynamic) {}
		return 1.25;
	}

	public var isOpen(default, null):Bool = false;

	var cam:FlxCamera;
	var onSelect:String->Void;
	var emotes:Array<OnlineEmoteDef> = [];
	var page:Int = 0;
	var hoveredSlot:Int = -1;
	var _drawnSig:String = '';
	var _openAge:Float = 0.0;
	var _cx:Float = 0.0;
	var _cy:Float = 0.0;

	var dimBg:FlxSprite;
	var titleSpr:FlxSprite;
	var wheelSpr:FlxSprite;
	var wheelBmp:BitmapData = null;
	var _blurBackdrop:BitmapData = null;
	var _blurSig:Int = 0;
	var labelsGroup:FlxGroup;
	var hubTagBg:FlxSprite;
	var hubTagTxt:FlxText;
	var hubTitleTxt:FlxText;
	var hubSubTxt:FlxText;
	var hintTxt:FlxText;
	var prevPageBtn:MiuixButton;
	var nextPageBtn:MiuixButton;
	var pageTxt:FlxText;
	var _pageCount:Int = 1;

	public function new(cam:FlxCamera, onSelect:String->Void)
	{
		super();
		this.cam = cam;
		this.onSelect = onSelect;
		visible = false;
		active = false;

		_cx = Math.floor(FlxG.width * 0.5);
		_cy = Math.floor(FlxG.height * 0.48);

		dimBg = new FlxSprite(0, 0).makeGraphic(FlxG.width, FlxG.height, 0x1E000000);
		dimBg.scrollFactor.set();
		dimBg.cameras = [cam];
		add(dimBg);

		var hdrLabel = isSpanish() ? 'Emotes' : 'Emotes';
		titleSpr = MiuixUI.makeText(_cx - 180, _cy - OUTER_R - 50, 360, hdrLabel, 24, 0xFFFFFFFF, true, CENTER, cam);
		cast(titleSpr, FlxText).setBorderStyle(FlxTextBorderStyle.OUTLINE, 0x88000000, 1.5);
		add(titleSpr);

		wheelSpr = new FlxSprite(_cx - CANVAS_SIZE * 0.5, _cy - CANVAS_SIZE * 0.5);
		wheelSpr.scrollFactor.set();
		wheelSpr.antialiasing = true;
		wheelSpr.cameras = [cam];
		add(wheelSpr);

		labelsGroup = new FlxGroup();
		add(labelsGroup);

		hubTagBg = new FlxSprite(_cx, _cy).makeGraphic(2, 2, 0x00000000);
		hubTagBg.visible = false;
		add(hubTagBg);
		hubTagTxt = MiuixUI.makeText(_cx, _cy, 10, '', 9, 0x00000000, true, CENTER, cam);
		hubTagTxt.visible = false;
		add(hubTagTxt);

		hubTitleTxt = MiuixUI.makeText(_cx - 68, _cy - 14, 136, 'Emotes', 14, 0xFFFFFFFF, true, CENTER, cam);
		hubTitleTxt.borderStyle = FlxTextBorderStyle.OUTLINE;
		hubTitleTxt.borderColor = 0x99000000;
		hubTitleTxt.borderSize = 1.4;
		add(hubTitleTxt);

		hubSubTxt = MiuixUI.makeText(_cx - 64, _cy + 8, 128, 'ESC', 10, 0xFFB0B0B0, false, CENTER, cam);
		add(hubSubTxt);

		var navY:Float = _cy + OUTER_R + 18;
		prevPageBtn = OnlineUiKit.styleMiuixSecondary(new MiuixButton(_cx - 98, navY, 44, 30, '<', function()
		{
			changePage(-1);
		}, OnlineUiKit.BTN_SECONDARY, OnlineUiKit.BTN_SECONDARY_HOVER, OnlineUiKit.BTN_SECONDARY_TXT, 10, 10, cam), 10);
		add(prevPageBtn);

		pageTxt = MiuixUI.makeText(_cx - 48, navY + 6, 96, '1 / 1', 12, OnlineUiKit.TXT_PRIMARY, true, CENTER, cam);
		pageTxt.borderStyle = FlxTextBorderStyle.OUTLINE;
		pageTxt.borderColor = 0xFF07080F;
		pageTxt.borderSize = 1.6;
		add(pageTxt);

		nextPageBtn = OnlineUiKit.styleMiuixSecondary(new MiuixButton(_cx + 54, navY, 44, 30, '>', function()
		{
			changePage(1);
		}, OnlineUiKit.BTN_SECONDARY, OnlineUiKit.BTN_SECONDARY_HOVER, OnlineUiKit.BTN_SECONDARY_TXT, 10, 10, cam), 10);
		add(nextPageBtn);

		var hintStr = isSpanish()
			? 'Click o 1-8 para usar | Rueda: página | ESC: cerrar'
			: 'Click or 1-8 to play | Scroll: page | ESC: close';
		hintTxt = MiuixUI.makeText(_cx - 280, navY + 38, 560, hintStr, 11, 0xFFE2E8F0, true, CENTER, cam);
		hintTxt.borderStyle = FlxTextBorderStyle.OUTLINE;
		hintTxt.borderColor = 0xFF060810;
		hintTxt.borderSize = 1.5;
		add(hintTxt);
	}

	public function setBackdrop(bd:BitmapData)
	{
		_blurBackdrop = bd;
		_blurSig++;
		_drawnSig = '';
	}

	public function openForCharacter(ch:Character)
	{
		openWithDefs(detectEmotes(ch));
	}

	public function openForNames(animNames:Array<String>)
	{
		openWithDefs(detectEmotesFromNames(animNames));
	}

	function openWithDefs(list:Array<OnlineEmoteDef>)
	{
		emotes = (list != null) ? list : [];
		page = 0;
		_pageCount = Std.int(Math.max(1, Math.ceil(emotes.length / SLOTS_PER_PAGE)));
		hoveredSlot = -1;
		_drawnSig = '';
		_openAge = 0.0;
		isOpen = true;
		visible = true;
		active = true;
		activeInstance = this;
		#if !mobile
		backend.MusicBeatState.ensureMouseCursorAlive(true);
		#else
		FlxG.mouse.visible = true;
		#end
		redrawWheel();
	}

	public function close()
	{
		if (isOpen)
			backend.Controls.suppressBack(0.22);
		isOpen = false;
		visible = false;
		active = false;
		hoveredSlot = -1;
		if (activeInstance == this) activeInstance = null;
	}

	function changePage(delta:Int)
	{
		if (_pageCount <= 1) return;
		page = (page + delta + _pageCount) % _pageCount;
		hoveredSlot = -1;
		_drawnSig = '';
		FlxG.sound.play(Paths.sound('scrollMenu', false), 0.4);
		redrawWheel();
	}

	function getPageSlice():Array<OnlineEmoteDef>
	{
		var start:Int = page * SLOTS_PER_PAGE;
		var end = Std.int(Math.min(emotes.length, start + SLOTS_PER_PAGE));
		return (start < end) ? emotes.slice(start, end) : [];
	}

	static function drawEmoteGlyph(g:openfl.display.Graphics, kind:String, cx:Float, cy:Float, col:Int)
	{
		g.lineStyle(3.2, 0xFF07080F, 1.0, false, LineScaleMode.NORMAL, CapsStyle.ROUND, JointStyle.ROUND);
		g.beginFill(col, 1.0);
		switch (kind)
		{
			case 'star':
				for (i in 0...10)
				{
					var a = -Math.PI * 0.5 + i * (Math.PI / 5.0);
					var r:Float = (i % 2 == 0) ? 13.0 : 5.8;
					var px:Float = cx + Math.cos(a) * r;
					var py:Float = cy + Math.sin(a) * r;
					if (i == 0) g.moveTo(px, py) else g.lineTo(px, py);
				}
				g.lineTo(cx, cy - 13.0);
			case 'attack':
				// bold comic lightning/impact jagged diamond
				g.moveTo(cx + 2, cy - 13);
				g.lineTo(cx - 9, cy + 1);
				g.lineTo(cx - 1, cy + 1);
				g.lineTo(cx - 3, cy + 13);
				g.lineTo(cx + 9, cy - 2);
				g.lineTo(cx + 1, cy - 2);
				g.lineTo(cx + 2, cy - 13);
			case 'dodge':
				// double swoosh chevron
				g.moveTo(cx - 10, cy - 8);
				g.lineTo(cx + 2, cy);
				g.lineTo(cx - 10, cy + 8);
				g.lineTo(cx - 4, cy + 8);
				g.lineTo(cx + 9, cy);
				g.lineTo(cx - 4, cy - 8);
				g.lineTo(cx - 10, cy - 8);
			case 'music':
				g.drawCircle(cx - 6, cy + 7, 5);
				g.drawCircle(cx + 6, cy + 4, 5);
				g.drawRect(cx - 2, cy - 10, 3.5, 16);
				g.drawRect(cx + 9, cy - 12, 3.5, 15);
				g.drawRect(cx - 2, cy - 12, 14.5, 4.5);
			case 'block':
				// comic shield
				g.moveTo(cx, cy - 12);
				g.lineTo(cx + 11, cy - 7);
				g.lineTo(cx + 8, cy + 5);
				g.lineTo(cx, cy + 13);
				g.lineTo(cx - 8, cy + 5);
				g.lineTo(cx - 11, cy - 7);
				g.lineTo(cx, cy - 12);
			case 'shoot':
				// crosshair ring
				g.endFill();
				g.drawCircle(cx, cy, 10);
				g.lineStyle(2.8, col, 1.0);
				g.drawCircle(cx, cy, 8.5);
				g.moveTo(cx - 13, cy); g.lineTo(cx + 13, cy);
				g.moveTo(cx, cy - 13); g.lineTo(cx, cy + 13);
				return;
			case 'laugh' | 'cheer':
				// happy d-grin arc
				g.moveTo(cx - 11, cy - 3);
				g.lineTo(cx + 11, cy - 3);
				g.curveTo(cx + 10, cy + 12, cx, cy + 12);
				g.curveTo(cx - 10, cy + 12, cx - 11, cy - 3);
			case 'sad' | 'scared':
				// teardrop / sweat drop
				g.moveTo(cx, cy - 12);
				g.curveTo(cx + 11, cy + 2, cx, cy + 12);
				g.curveTo(cx - 11, cy + 2, cx, cy - 12);
			case 'scream' | 'hurt':
				// 8-point comic burst
				for (i in 0...16)
				{
					var a = i * (Math.PI / 8.0);
					var r:Float = (i % 2 == 0) ? 13.0 : 6.5;
					var px:Float = cx + Math.cos(a) * r;
					var py:Float = cy + Math.sin(a) * r;
					if (i == 0) g.moveTo(px, py) else g.lineTo(px, py);
				}
				g.lineTo(cx + 13.0, cy);
			case 'idea' | 'charge':
				g.drawCircle(cx, cy - 3, 9.5);
				g.drawRoundRect(cx - 5, cy + 6, 10, 6, 3, 3);
			case 'talk':
				g.drawRoundRect(cx - 12, cy - 9, 24, 15, 7, 7);
				g.moveTo(cx - 5, cy + 6);
				g.lineTo(cx - 9, cy + 12);
				g.lineTo(cx + 1, cy + 6);
			default:
				// custom emote sparkle diamond
				g.moveTo(cx, cy - 13);
				g.lineTo(cx + 11, cy);
				g.lineTo(cx, cy + 13);
				g.lineTo(cx - 11, cy);
				g.lineTo(cx, cy - 13);
		}
		g.endFill();
	}

	function traceWedgePath(g:openfl.display.Graphics, cx:Float, cy:Float, rIn:Float, rOut:Float, a0:Float, a1:Float)
	{
		var steps = 18;
		for (i in 0...steps + 1)
		{
			var a:Float = a0 + (a1 - a0) * (i / steps);
			var px:Float = cx + Math.cos(a) * rOut;
			var py:Float = cy + Math.sin(a) * rOut;
			if (i == 0) g.moveTo(px, py) else g.lineTo(px, py);
		}
		var j:Int = steps;
		while (j >= 0)
		{
			var a:Float = a0 + (a1 - a0) * (j / steps);
			g.lineTo(cx + Math.cos(a) * rIn, cy + Math.sin(a) * rIn);
			j--;
		}
		g.lineTo(cx + Math.cos(a0) * rOut, cy + Math.sin(a0) * rOut);
	}

	function makeBackdropMatrix(drawX:Float, drawY:Float):openfl.geom.Matrix
	{
		var sx = _blurBackdrop.width / Math.max(1.0, FlxG.width);
		var sy = _blurBackdrop.height / Math.max(1.0, FlxG.height);
		var mat = new openfl.geom.Matrix();
		mat.translate(-drawX * sx, -drawY * sy);
		mat.scale(1.0 / sx, 1.0 / sy);
		return mat;
	}

	function drawWedge(g:openfl.display.Graphics, cx:Float, cy:Float, rIn:Float, rOut:Float, a0:Float, a1:Float, fillCol:Int, fillAlpha:Float, strokeW:Float, strokeCol:Int, strokeAlpha:Float = 0.85, sheenAlpha:Float = 0.14)
	{
		var mid = CANVAS_SIZE * 0.5;
		var hasBd = (_blurBackdrop != null && _blurBackdrop.width > 0 && _blurBackdrop.height > 0);
		if (hasBd)
		{
			g.lineStyle(0, 0, 0);
			g.beginBitmapFill(_blurBackdrop, makeBackdropMatrix(_cx - mid, _cy - mid), false, true);
			traceWedgePath(g, cx, cy, rIn, rOut, a0, a1);
			g.endFill();
		}
		g.lineStyle(0, 0, 0);
		g.beginFill(fillCol, fillAlpha);
		traceWedgePath(g, cx, cy, rIn, rOut, a0, a1);
		g.endFill();
		if (sheenAlpha > 0.005)
		{
			var gm = new openfl.geom.Matrix();
			gm.createGradientBox(rOut * 2.0, rOut * 2.0, Math.PI * 0.5, cx - rOut, cy - rOut);
			g.beginGradientFill(openfl.display.GradientType.LINEAR, [0xFFFFFF, 0xFFFFFF, 0x000000], [sheenAlpha, sheenAlpha * 0.14, 0.04], [0, 118, 255], gm);
			traceWedgePath(g, cx, cy, rIn, rOut, a0, a1);
			g.endFill();
		}
		g.lineStyle(strokeW, strokeCol, strokeAlpha, false, LineScaleMode.NORMAL, CapsStyle.ROUND, JointStyle.ROUND);
		traceWedgePath(g, cx, cy, rIn, rOut, a0, a1);
	}

	function redrawWheel()
	{
		var slice = getPageSlice();
		var count:Int = slice.length;
		var sig = '$page|$count|$hoveredSlot|${emotes.length}|$_blurSig';
		if (sig == _drawnSig) return;
		_drawnSig = sig;

		for (m in labelsGroup.members.copy())
		{
			labelsGroup.remove(m, true);
			if (m != null) try { m.destroy(); } catch (_:Dynamic) {}
		}

		var shp = new Shape();
		var g = shp.graphics;
		var mid = CANVAS_SIZE * 0.5;

		// Miuix frosted translucent glass radial wheel (sampled from cached stage blur when available)
		if (count == 0)
		{
			drawWedge(g, mid, mid, INNER_R + 4, OUTER_R, 0, Math.PI * 2, 0x111827, 0.36, 1.2, 0xFFFFFF, 0.28, 0.12);
		}
		else
		{
			var drawSlots = Std.int(Math.max(4, count));
			var stepA = (Math.PI * 2.0) / drawSlots;
			var gapA = 0.032;
			for (i in 0...drawSlots)
			{
				var aCenter = -Math.PI * 0.5 + i * stepA;
				var a0 = aCenter - stepA * 0.5 + gapA * 0.5;
				var a1 = aCenter + stepA * 0.5 - gapA * 0.5;
				var hasItem = (i < count);
				var isHov = hasItem && (i == hoveredSlot);
				var push:Float = isHov ? 6.0 : 0.0;
				var wx:Float = mid + Math.cos(aCenter) * push;
				var wy:Float = mid + Math.sin(aCenter) * push;

				var fillCol:Int = hasItem ? (isHov ? (OnlineUiKit.ACCENT_BLUE & 0xFFFFFF) : 0x111827) : 0x111827;
				var fillAlp:Float = hasItem ? (isHov ? 0.62 : 0.36) : 0.16;
				var borderAlp:Float = isHov ? 0.78 : (hasItem ? 0.28 : 0.12);
				var sheen:Float = isHov ? 0.20 : (hasItem ? 0.12 : 0.05);
				drawWedge(g, wx, wy, INNER_R + 5, OUTER_R, a0, a1, fillCol, fillAlp, isHov ? 1.8 : 1.2, 0xFFFFFF, borderAlp, sheen);

				if (hasItem)
				{
					var labelR = (INNER_R + OUTER_R) * 0.52;
					var sx:Float = _cx + (wx - mid) + Math.cos(aCenter) * labelR;
					var sy:Float = _cy + (wy - mid) + Math.sin(aCenter) * labelR;
					var lbl = MiuixUI.makeText(sx - 58, sy - 9, 116, slice[i].label, 13, 0xFFFFFFFF, true, CENTER, cam);
					lbl.borderStyle = FlxTextBorderStyle.OUTLINE;
					lbl.borderColor = 0xAA000000;
					lbl.borderSize = 1.5;
					labelsGroup.add(lbl);

					var numR:Float = INNER_R + 22;
					var nx:Float = _cx + (wx - mid) + Math.cos(aCenter) * numR;
					var ny:Float = _cy + (wy - mid) + Math.sin(aCenter) * numR;
					var nTxt = MiuixUI.makeText(nx - 10, ny - 7, 20, Std.string(i + 1), 10, isHov ? 0xFFFFFFFF : 0xFFD0D8E8, true, CENTER, cam);
					nTxt.borderStyle = FlxTextBorderStyle.OUTLINE;
					nTxt.borderColor = 0xAA000000;
					nTxt.borderSize = 1.1;
					labelsGroup.add(nTxt);
				}
			}
		}

		// frosted translucent Miuix center hub
		if (_blurBackdrop != null && _blurBackdrop.width > 0 && _blurBackdrop.height > 0)
		{
			g.lineStyle(0, 0, 0);
			g.beginBitmapFill(_blurBackdrop, makeBackdropMatrix(_cx - mid, _cy - mid), false, true);
			g.drawCircle(mid, mid, INNER_R - 1);
			g.endFill();
		}
		g.lineStyle(0, 0, 0);
		g.beginFill(0x111827, 0.42);
		g.drawCircle(mid, mid, INNER_R - 1);
		g.endFill();
		var hubGrad = new openfl.geom.Matrix();
		hubGrad.createGradientBox(INNER_R * 2.0, INNER_R * 2.0, Math.PI * 0.5, mid - INNER_R, mid - INNER_R);
		g.beginGradientFill(openfl.display.GradientType.LINEAR, [0xFFFFFF, 0xFFFFFF, 0x000000], [0.15, 0.02, 0.05], [0, 120, 255], hubGrad);
		g.drawCircle(mid, mid, INNER_R - 1);
		g.endFill();
		g.lineStyle(1.3, 0xFFFFFF, 0.32);
		g.drawCircle(mid, mid, INNER_R - 1);

		if (wheelBmp == null || wheelBmp.width != CANVAS_SIZE || wheelBmp.height != CANVAS_SIZE)
		{
			var staleWheelGfx = FlxG.bitmap.get('__online_emote_wheel_live');
			if (staleWheelGfx != null && staleWheelGfx.useCount <= 0)
			{
				staleWheelGfx.persist = false;
				try { Paths.destroyGraphic(staleWheelGfx); } catch (_:Dynamic) {}
			}
			if (wheelBmp != null) try { wheelBmp.dispose(); } catch (_:Dynamic) {}
			wheelBmp = new BitmapData(CANVAS_SIZE, CANVAS_SIZE, true, 0x00000000);
			wheelBmp.draw(shp, null, null, null, null, true);
			wheelSpr.loadGraphic(FlxGraphic.fromBitmapData(wheelBmp, false, '__online_emote_wheel_live', true));
		}
		else
		{
			wheelBmp.fillRect(wheelBmp.rect, 0x00000000);
			wheelBmp.draw(shp, null, null, null, null, true);
			if (wheelBmp.image != null)
				wheelBmp.image.dirty = true;
			wheelSpr.dirty = true;
		}
		wheelSpr.setPosition(_cx - CANVAS_SIZE * 0.5, _cy - CANVAS_SIZE * 0.5);

		hubTagBg.visible = false;
		hubTagTxt.visible = false;
		if (count == 0)
		{
			hubTitleTxt.text = isSpanish() ? 'Sin emotes' : 'No emotes';
			hubSubTxt.text = '';
		}
		else if (hoveredSlot >= 0 && hoveredSlot < count)
		{
			var item = slice[hoveredSlot];
			hubTitleTxt.text = item.label;
			var rawId:String = item.anim.length > 16 ? (item.anim.substr(0, 15) + '…') : item.anim;
			hubSubTxt.text = rawId;
		}
		else
		{
			hubTitleTxt.text = 'EMOTES';
			hubSubTxt.text = 'ESC';
		}

		var showNav = (_pageCount > 1);
		prevPageBtn.visible = showNav;
		nextPageBtn.visible = showNav;
		pageTxt.visible = showNav;
		pageTxt.text = '${page + 1} / $_pageCount';
	}

	function triggerSlot(slotIdx:Int)
	{
		var slice = getPageSlice();
		if (slotIdx < 0 || slotIdx >= slice.length)
		{
			close();
			return;
		}
		var chosen = slice[slotIdx];
		close();
		if (onSelect != null) onSelect(chosen.anim);
	}

	override public function update(elapsed:Float)
	{
		if (!isOpen) return;
		super.update(elapsed);
		_openAge += elapsed;

		var slice = getPageSlice();
		var count:Int = slice.length;
		var mp = FlxG.mouse.getScreenPosition(cam);
		var dx:Float = mp.x - _cx;
		var dy:Float = mp.y - _cy;
		var dist = Math.sqrt(dx * dx + dy * dy);

		var nextHover = -1;
		if (count > 0 && dist >= INNER_R + 2 && dist <= OUTER_R + POP_DIST + 16)
		{
			var drawSlots = Std.int(Math.max(4, count));
			var stepA = (Math.PI * 2.0) / drawSlots;
			var ang = Math.atan2(dy, dx) + Math.PI * 0.5 + stepA * 0.5;
			while (ang < 0) ang += Math.PI * 2.0;
			while (ang >= Math.PI * 2.0) ang -= Math.PI * 2.0;
			var idx:Int = Std.int(Math.floor(ang / stepA)) % drawSlots;
			if (idx < count) nextHover = idx;
		}
		if (nextHover != hoveredSlot)
		{
			hoveredSlot = nextHover;
			if (hoveredSlot >= 0)
				FlxG.sound.play(Paths.sound('scrollMenu', false), 0.28);
			redrawWheel();
		}

		var wheel:Int = MiuixUI.getPointerWheel();
		if (wheel != 0 && _pageCount > 1)
			changePage(wheel > 0 ? -1 : 1);

		for (ki in 0...NUM_KEYS.length)
		{
			if (ki < count && FlxG.keys.anyJustPressed([NUM_KEYS[ki]]))
			{
				triggerSlot(ki);
				return;
			}
		}

		if (FlxG.keys.justPressed.ESCAPE #if (!mobile && FLX_MOUSE) || FlxG.mouse.justPressedRight #end #if android || FlxG.android.justReleased.BACK #end)
		{
			FlxG.sound.play(Paths.sound('cancelMenu', false), 0.35);
			close();
			return;
		}

		#if FLX_TOUCH
		if (_openAge > 0.06)
		{
			for (touch in FlxG.touches.justStarted())
			{
				var tp = touch.getScreenPosition(cam);
				var tOverNav = (_pageCount > 1 && tp.y >= _cy + OUTER_R + 12 && tp.y <= _cy + OUTER_R + 54 && Math.abs(tp.x - _cx) <= 112);
				if (tOverNav) continue;
				var tdx:Float = tp.x - _cx;
				var tdy:Float = tp.y - _cy;
				var tdist = Math.sqrt(tdx * tdx + tdy * tdy);
				if (count > 0 && tdist >= INNER_R + 2 && tdist <= OUTER_R + POP_DIST + 18)
				{
					var drawSlotsT = Std.int(Math.max(4, count));
					var stepAT = (Math.PI * 2.0) / drawSlotsT;
					var angT = Math.atan2(tdy, tdx) + Math.PI * 0.5 + stepAT * 0.5;
					while (angT < 0) angT += Math.PI * 2.0;
					while (angT >= Math.PI * 2.0) angT -= Math.PI * 2.0;
					var idxT:Int = Std.int(Math.floor(angT / stepAT)) % drawSlotsT;
					if (idxT < count)
					{
						triggerSlot(idxT);
						return;
					}
				}
				close();
				return;
			}
		}
		#end

		if (FlxG.mouse.justPressed && _openAge > 0.06)
		{
			var overNav = (_pageCount > 1 && mp.y >= _cy + OUTER_R + 12 && mp.y <= _cy + OUTER_R + 54 && Math.abs(mp.x - _cx) <= 112);
			if (!overNav)
			{
				if (hoveredSlot >= 0 && hoveredSlot < count)
					triggerSlot(hoveredSlot);
				else
					close();
			}
		}
	}

	override public function destroy()
	{
		if (activeInstance == this) activeInstance = null;
		_blurBackdrop = null;
		var bmpToDispose = wheelBmp;
		wheelBmp = null;
		super.destroy();
		var wheelGfx = FlxG.bitmap.get('__online_emote_wheel_live');
		if (wheelGfx != null)
		{
			var sameBmp = (bmpToDispose != null && wheelGfx.bitmap == bmpToDispose);
			if (wheelGfx.useCount <= 0)
			{
				wheelGfx.persist = false;
				try { Paths.destroyGraphic(wheelGfx); } catch (_:Dynamic) {}
				if (sameBmp) bmpToDispose = null;
			}
			else if (sameBmp)
			{
				bmpToDispose = null;
			}
		}
		if (bmpToDispose != null)
		{
			try { bmpToDispose.dispose(); } catch (_:Dynamic) {}
		}
	}
}

class SoloEmoteButton extends FlxGroup
{
	var cam:FlxCamera;
	var onToggle:Void->Void;
	var bg:FlxSprite;
	var icon:FlxSprite;
	var btnSize:Int = 68;
	var _cooldown:Float = 0.0;

	public function new(cam:FlxCamera, onToggle:Void->Void)
	{
		super();
		this.cam = cam;
		this.onToggle = onToggle;
		OnlineEmoteWheel.activeSoloBtn = this;

		var hasPauseBtn:Bool = (mobile.TouchHitbox.current != null && backend.ClientPrefs.data.hitboxPauseButton);
		var bx:Float = hasPauseBtn ? (FlxG.width - 166) : (FlxG.width - 88);
		var by:Float = 20;

		bg = new FlxSprite(bx, by, OnlineInGameChat.makeMiuixMicCircleBg(btnSize, 0));
		bg.antialiasing = true;
		bg.alpha = 0.96;
		bg.scrollFactor.set();
		if (cam != null) bg.cameras = [cam];
		add(bg);

		icon = new FlxSprite(bx, by, OnlineInGameChat.makeEmoteIconBitmap(btnSize));
		icon.antialiasing = true;
		icon.alpha = 0.98;
		icon.scrollFactor.set();
		if (cam != null) icon.cameras = [cam];
		add(icon);
	}

	public function containsScreenPoint(sx:Float, sy:Float):Bool
	{
		if (bg == null) return false;
		return sx >= bg.x - 10 && sx < bg.x + btnSize + 10 && sy >= bg.y - 10 && sy < bg.y + btnSize + 10;
	}

	override public function update(elapsed:Float)
	{
		super.update(elapsed);
		if (_cooldown > 0) _cooldown -= elapsed;
		if (bg == null) return;
		var hideBtn:Bool = OnlineEmoteWheel.isAnyOpen();
		bg.visible = !hideBtn;
		if (icon != null) icon.visible = !hideBtn;
		if (hideBtn || _cooldown > 0) return;

		var hit:Bool = false;
		#if FLX_TOUCH
		if (FlxG.touches != null && FlxG.touches.list != null)
		{
			for (t in FlxG.touches.list)
			{
				if (t != null && t.justPressed)
				{
					var sp = t.getScreenPosition(cam);
					if (containsScreenPoint(sp.x, sp.y)) { hit = true; break; }
				}
			}
		}
		#end
		if (!hit && FlxG.mouse != null && FlxG.mouse.justPressed)
		{
			var mp = FlxG.mouse.getScreenPosition(cam);
			if (containsScreenPoint(mp.x, mp.y)) hit = true;
		}
		if (hit && onToggle != null)
		{
			_cooldown = 0.16;
			onToggle();
		}
	}

	override public function destroy()
	{
		if (OnlineEmoteWheel.activeSoloBtn == this) OnlineEmoteWheel.activeSoloBtn = null;
		super.destroy();
	}
}
