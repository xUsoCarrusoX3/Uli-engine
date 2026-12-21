package mobile.substates;

import options.BaseOptionsMenu;
import options.Option;

class MobileSettingsSubState extends BaseOptionsMenu
{
	private var previewHitbox:mobile.TouchHitbox;
	private var previewAuxButtons:mobile.TouchAuxButtons;
	private var extraKeysActionOpt:Option;
	private var auxButtonsActionOpt:Option;
	private var extraControlCooldown:Float = 0;

	public function new()
	{
		ClientPrefs.sanitizeExtraKeys();

		title = Language.getPhrase('mobile_menu', 'Mobile');
		rpcTitle = 'Mobile Settings';

		var optCtrl = new Option('Mobile Controls:',
			'Choose touch controls: Hitbox (zones), V-Slice (classic FNF Mobile arrows), or V-Slice + Hitbox (V-Slice visuals with full-screen Hitbox columns).',
			'mobileControls',
			STRING,
			['Hitbox', 'V-Slice', 'V-Slice + Hitbox']);
		optCtrl.onChange = refreshPreview;
		addOption(optCtrl);

		var optWide = new Option('16:9 Aspect Ratio',
			'If checked, forces a 16:9 (1280x720) letterboxed view for mod/stage compatibility instead of fullscreen.',
			'wideScreen169',
			BOOL);
		optWide.onChange = onChangeWideScreen;
		addOption(optWide);

		#if mobile
		var optPause = new Option('Pause Button',
			'If checked, shows the on-screen || Pause button during songs.',
			'hitboxPauseButton',
			BOOL);
		addOption(optPause);

		var optVib = new Option('Vibration',
			'If checked, enables phone vibration on title screen, menus, and touch buttons.',
			'vibration',
			BOOL);
		optVib.onChange = function() {
			if (ClientPrefs.data.vibration)
				mobile.MobileHaptic.vibrate(42, 195);
		};
		addOption(optVib);

		#if android
		var optFnfIcon = new Option('FNF Original App Icon',
			"Enabled by default. Uncheck to switch the Android launcher icon to the Uli Engine logo (launcher may take a few seconds to refresh).",
			'fnfOriginalAppIcon',
			BOOL);
		optFnfIcon.onChange = function() {
			ClientPrefs.saveSettings();
			mobile.StorageUtil.setFnfOriginalAppIcon(ClientPrefs.data.fnfOriginalAppIcon);
		};
		addOption(optFnfIcon);
		#end
		#end

		#if !mobile
		var optPreview = new Option('Preview Hitbox on PC',
			'If checked, displays the mobile Hitbox on PC in gameplay and previews it here.',
			'hitboxPreview',
			BOOL);
		optPreview.onChange = refreshPreview;
		addOption(optPreview);
		#end

		var optLoc = new Option('Hitbox Location:',
			'Where to place the Extra Keys row (Bottom or Top).',
			'hitboxLocation',
			STRING,
			['Bottom', 'Top']);
		optLoc.onChange = refreshPreview;
		addOption(optLoc);

		var optAlpha = new Option('Hitbox Opacity',
			'Opacity of the Hitbox buttons (0% hides them completely).',
			'hitboxAlpha',
			PERCENT);
		optAlpha.scrollSpeed = 1.6;
		optAlpha.minValue = 0.0;
		optAlpha.maxValue = 1.0;
		optAlpha.changeValue = 0.1;
		optAlpha.decimals = 1;
		optAlpha.onChange = refreshPreview;
		addOption(optAlpha);

		var optHints = new Option('Hitbox Hints',
			'If checked, shows key labels (LEFT, DOWN, Shift, Space...) on the Hitbox.',
			'hitboxHints',
			BOOL);
		optHints.onChange = refreshPreview;
		addOption(optHints);

		var optExtra = new Option('Extra Keys:',
			'Number of extra touch keys (0 to 8) for mechanics like Shift, Space, etc.',
			'extraKey',
			INT);
		optExtra.minValue = 0;
		optExtra.maxValue = ClientPrefs.MAX_EXTRA_KEYS;
		optExtra.changeValue = 1;
		optExtra.onChange = refreshPreview;
		addOption(optExtra);

		extraKeysActionOpt = new Option('Configure Extra Keys >',
			'Tap or press ACCEPT to assign keyboard keys (Shift, Space, Ctrl, Alt...) to Extra Keys 1-8.',
			'extraKeyReturn1',
			STRING,
			[ClientPrefs.data.extraKeyReturn1]);
		extraKeysActionOpt.getValue = getExtraKeysSummary;
		extraKeysActionOpt.setValue = function(_:Dynamic):Dynamic return getExtraKeysSummary();
		addOption(extraKeysActionOpt);

		var optExtraText = new Option('Extra Keys Text',
			'If checked, shows the assigned key names (SPACE, SHIFT, etc.) on the Extra Keys.',
			'extraKeyText',
			BOOL);
		optExtraText.onChange = refreshPreview;
		addOption(optExtraText);

		var optAuxEnable = new Option('Auxiliary Buttons',
			'If checked, shows compact customizable touch buttons (like Enter, Arrows, Esc, etc.) independently from the giant Hitbox.',
			'auxButtonsEnabled',
			BOOL);
		optAuxEnable.onChange = refreshPreview;
		addOption(optAuxEnable);

		var optAuxMode = new Option('Aux Buttons Scope:',
			'Where auxiliary touch buttons appear: Gameplay only, or both Gameplay and the Pause menu.',
			'auxButtonsMode',
			STRING,
			['Gameplay', 'Gameplay + Pause']);
		addOption(optAuxMode);

		auxButtonsActionOpt = new Option('Customize Aux Buttons >',
			'Tap or press ACCEPT to add/remove compact buttons, drag X/Y position, scale, opacity, and assign any keyboard key.',
			'auxButtonsJson',
			STRING,
			[getAuxButtonsSummary()]);
		auxButtonsActionOpt.getValue = getAuxButtonsSummary;
		auxButtonsActionOpt.setValue = function(_:Dynamic):Dynamic return getAuxButtonsSummary();
		addOption(auxButtonsActionOpt);

		super();

		previewHitbox = new mobile.TouchHitbox(true);
		insert(1, previewHitbox);
		previewAuxButtons = new mobile.TouchAuxButtons(true);
		insert(2, previewAuxButtons);
		refreshPreview();
	}

	private function getAuxButtonsSummary():String
	{
		var list = ClientPrefs.getAuxButtons();
		if (list == null || list.length == 0)
			return '0';
		var keys:Array<String> = [];
		var limit = Std.int(Math.min(5, list.length));
		for (i in 0...limit)
			keys.push(list[i].key);
		var tail:String = (list.length > limit) ? ' +' + (list.length - limit) : '';
		return '${list.length} (${keys.join("/")}$tail)';
	}

	private function updateAuxButtonsSummaryText()
	{
		if (auxButtonsActionOpt == null) return;
		var summary:String = getAuxButtonsSummary();
		auxButtonsActionOpt.options = [summary];
		auxButtonsActionOpt.curOption = 0;
		updateTextFrom(auxButtonsActionOpt);
		if (auxButtonsActionOpt.child != null)
		{
			auxButtonsActionOpt.child.scaleX = 1.0;
			var availW = Math.max(220, FlxG.width - 780);
			if (auxButtonsActionOpt.child.width > availW)
				auxButtonsActionOpt.child.scaleX = availW / auxButtonsActionOpt.child.width;
		}
	}

	private function getExtraKeysSummary():String
	{
		ClientPrefs.sanitizeExtraKeys();
		var showCount = Std.int(Math.max(4, Math.min(ClientPrefs.MAX_EXTRA_KEYS, ClientPrefs.data.extraKey)));
		var parts:Array<String> = [];
		for (i in 0...showCount)
		{
			var v:Dynamic = Reflect.field(ClientPrefs.data, 'extraKeyReturn' + (i + 1));
			parts.push(ClientPrefs.isValidExtraKeyName(v) ? cast(v, String) : ClientPrefs.DEFAULT_EXTRA_KEYS[i]);
		}
		return parts.join(' / ');
	}

	private function updateExtraKeysSummaryText()
	{
		if (extraKeysActionOpt == null) return;
		var summary:String = getExtraKeysSummary();
		extraKeysActionOpt.options = [summary];
		extraKeysActionOpt.curOption = 0;
		updateTextFrom(extraKeysActionOpt);
		if (extraKeysActionOpt.child != null)
		{
			extraKeysActionOpt.child.scaleX = 1.0;
			var availW = Math.max(220, FlxG.width - 780);
			if (extraKeysActionOpt.child.width > availW)
				extraKeysActionOpt.child.scaleX = availW / extraKeysActionOpt.child.width;
		}
	}

	private function onChangeWideScreen()
	{
		FlxG.scaleMode = new mobile.MobileScaleMode();
		for (cam in FlxG.cameras.list)
		{
			if (cam != null && !Std.isOfType(cam, backend.WidescreenUtil.WideHudCamera))
				cam.setSize(FlxG.width, FlxG.height);
		}
		recenterMenuLayout();
		if (FlxG.state != null && Std.isOfType(FlxG.state, options.OptionsState))
			cast(FlxG.state, options.OptionsState).recenterLayout();
		mobile.TouchPad.repositionAll();
		mobile.TouchAuxButtons.repositionAll();
		refreshPreview();
	}

	private function refreshPreview()
	{
		updateExtraKeysSummaryText();
		updateAuxButtonsSummaryText();
		if (previewHitbox != null)
		{
			#if mobile
			previewHitbox.visible = true;
			#else
			previewHitbox.visible = ClientPrefs.data.hitboxPreview;
			#end
			previewHitbox.rebuildLayout();
		}
		if (previewAuxButtons != null)
		{
			#if mobile
			previewAuxButtons.visible = ClientPrefs.data.auxButtonsEnabled;
			#else
			previewAuxButtons.visible = ClientPrefs.data.auxButtonsEnabled && ClientPrefs.data.hitboxPreview;
			#end
			previewAuxButtons.rebuildLayout();
		}
	}

	private function openAuxButtonsSubState()
	{
		extraControlCooldown = 0.25;
		#if mobile
		if (touchPad != null)
		{
			touchPad.visible = false;
			touchPad.active = false;
		}
		if (resetPillBtn != null)
		{
			resetPillBtn.visible = false;
			resetPillBtn.active = false;
		}
		#end
		var sub = new MobileAuxButtonsSubState();
		sub.onChanged = refreshPreview;
		openSubState(sub);
	}

	private function openExtraKeysSubState()
	{
		extraControlCooldown = 0.25;
		#if mobile
		if (touchPad != null)
		{
			touchPad.visible = false;
			touchPad.active = false;
		}
		if (resetPillBtn != null)
		{
			resetPillBtn.visible = false;
			resetPillBtn.active = false;
		}
		#end
		var sub = new MobileExtraControl();
		sub.onChanged = refreshPreview;
		openSubState(sub);
	}

	override function resetCurrentOption()
	{
		if (curOption == extraKeysActionOpt)
		{
			for (i in 0...ClientPrefs.MAX_EXTRA_KEYS)
				Reflect.setField(ClientPrefs.data, 'extraKeyReturn' + (i + 1), ClientPrefs.DEFAULT_EXTRA_KEYS[i]);
			ClientPrefs.saveSettings();
			refreshPreview();
			FlxG.sound.play(Paths.sound('cancelMenu'));
			return;
		}
		if (curOption == auxButtonsActionOpt)
		{
			ClientPrefs.setAuxButtons(ClientPrefs.getDefaultAuxButtons());
			ClientPrefs.saveSettings();
			refreshPreview();
			FlxG.sound.play(Paths.sound('cancelMenu'));
			return;
		}
		super.resetCurrentOption();
	}

	override public function closeSubState()
	{
		super.closeSubState();
		#if mobile
		if (touchPad != null)
		{
			touchPad.visible = true;
			touchPad.active = true;
		}
		if (resetPillBtn != null)
		{
			resetPillBtn.visible = true;
			resetPillBtn.active = true;
		}
		#end
		refreshPreview();
		extraControlCooldown = 0.28;
		nextAccept = 8;
	}

	override public function update(elapsed:Float)
	{
		if (extraControlCooldown > 0)
			extraControlCooldown -= elapsed;

		if (subState != null)
		{
			super.update(elapsed);
			return;
		}

		if ((curOption == extraKeysActionOpt || curOption == auxButtonsActionOpt) && extraControlCooldown <= 0)
		{
			var isAuxRow = (curOption == auxButtonsActionOpt);
			if (controls.ACCEPT)
			{
				if (isAuxRow) openAuxButtonsSubState();
				else openExtraKeysSubState();
				return;
			}

			// allow tapping the already-selected action row directly to open the substate
			if (nextAccept <= 0 && FlxG.mouse.justPressed #if mobile && !mobile.TouchPad.isAnyPointerOver() #end)
			{
				#if mobile
				var hitReset:Bool = (resetPillBtn != null && FlxG.mouse.overlaps(resetPillBtn));
				#else
				var hitReset = false;
				#end
				if (!hitReset && curSelected >= 0 && curSelected < grpOptions.members.length)
				{
					var item = grpOptions.members[curSelected];
					if (item != null && item.visible)
					{
						var cy:Float = item.y + (item.height * 0.5);
						var tappedRow = FlxG.mouse.overlaps(item)
							|| (Math.abs(FlxG.mouse.y - cy) <= 38 && FlxG.mouse.x >= 60 && FlxG.mouse.x <= FlxG.width - 60);
						if (tappedRow)
						{
							if (isAuxRow) openAuxButtonsSubState();
							else openExtraKeysSubState();
							return;
						}
					}
				}
			}

			// suppress BaseOptionsMenu LEFT/RIGHT STRING cycling on this action row
			if (controls.UI_LEFT || controls.UI_RIGHT)
			{
				var savedNext:Int = nextAccept;
				nextAccept = 2;
				super.update(elapsed);
				nextAccept = savedNext;
				return;
			}
		}

		super.update(elapsed);
	}
}
