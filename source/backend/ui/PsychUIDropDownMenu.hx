package backend.ui;

import backend.ui.PsychUIBox.UIStyleData;

class PsychUIDropDownMenu extends PsychUIInputText
{
	public static final CLICK_EVENT = "dropdown_click";
	public static var activeOpenMenu:PsychUIDropDownMenu = null;

	public static function isMouseOverOpenList(?cam:FlxCamera):Bool
	{
		if (activeOpenMenu == null || !activeOpenMenu.exists || !activeOpenMenu.visible || !activeOpenMenu.isListOpen)
			return false;
		return activeOpenMenu.isPointOverListArea(cam);
	}

	public var list(default, set):Array<String> = [];
	public var button:FlxSprite;
	public var onSelect:Int->String->Void;
	public var maxVisibleItems:Int = 9;
	public var isListOpen(default, null):Bool = false;

	public var selectedIndex(default, set):Int = -1;
	public var selectedLabel(default, set):String = null;

	var _curFilter:Array<String>;
	var _itemWidth:Float = 0;
	var _tapInText:Bool = false;
	var _draggingList:Bool = false;
	var _didDragList:Bool = false;
	var _dragStartY:Float = 0;
	var _dragStartScroll:Int = 0;
	var _scrollTrack:FlxSprite;
	var _scrollThumb:FlxSprite;

	public function new(x:Float, y:Float, list:Array<String>, callback:Int->String->Void, ?width:Float = 100)
	{
		super(x, y);
		if(list == null) list = [];

		_itemWidth = width - 2;
		setGraphicSize(width, 20);
		updateHitbox();
		textObj.y += 2;

		button = new FlxSprite(behindText.width + 1, 0).loadGraphic(Paths.image('psych-ui/dropdown_button', 'embed'), true, 20, 20);
		button.animation.add('normal', [0], false);
		button.animation.add('pressed', [1], false);
		button.animation.play('normal', true);
		add(button);

		_scrollTrack = new FlxSprite().makeGraphic(5, 1, 0xFF2B2F3A);
		_scrollTrack.visible = false;
		_scrollTrack.exists = false;
		add(_scrollTrack);

		_scrollThumb = new FlxSprite().makeGraphic(5, 1, 0xFF7B93FF);
		_scrollThumb.visible = false;
		_scrollThumb.exists = false;
		add(_scrollThumb);

		onSelect = callback;

		onChange = function(old:String, cur:String)
		{
			if(old != cur)
			{
				_curFilter = this.list.filter(function(str:String) return str.toLowerCase().startsWith(cur.toLowerCase()));
				showDropDown(true, 0, _curFilter);
			}
		}
		onPressEnter = function(_)
		{
			var typed:String = (text != null) ? text.trim() : '';
			if (typed.length > 0 && this.list != null && this.list.length > 0)
			{
				var typedLow = typed.toLowerCase();
				var exactIdx = -1;
				var prefixIdx = -1;
				for (i in 0...this.list.length)
				{
					var optLow = this.list[i].toLowerCase();
					if (optLow == typedLow) { exactIdx = i; break; }
					if (prefixIdx < 0 && optLow.startsWith(typedLow)) prefixIdx = i;
				}
				var matchIdx:Int = (exactIdx >= 0) ? exactIdx : prefixIdx;
				if (matchIdx >= 0)
				{
					clickedOn(matchIdx, this.list[matchIdx]);
					return;
				}
			}
			if (PsychUIInputText.focusOn == this)
				PsychUIInputText.focusOn = null;
		}
		unfocus = function()
		{
			_tapInText = false;
			_draggingList = false;
			_didDragList = false;
			showDropDown(false);
		}

		for (option in list)
			addOption(option);

		selectedIndex = 0;
		showDropDown(false);
	}

	inline function getHitCam(?cam:FlxCamera):FlxCamera
	{
		if (cam != null && cam.scroll != null) return cam;
		if (cameras != null && cameras.length > 0 && cameras[0] != null && cameras[0].scroll != null) return cameras[0];
		return camera;
	}

	override function wantsNativeAndroidInput():Bool
		return false;

	override function wantsSoftKeyboard():Bool
	{
		#if android
		return false;
		#else
		return _tapInText;
		#end
	}

	override function onBehindTextFocused()
	{
		#if android
		_tapInText = false;
		#else
		_tapInText = true;
		#end
	}

	override function shouldKeepFocusOnPress():Bool
	{
		var hc = getHitCam();
		return FlxG.mouse.overlaps(button, hc) || (isListOpen && isPointOverListArea(hc));
	}

	public function isPointOverListArea(?cam:FlxCamera):Bool
	{
		if (!isListOpen || bg == null) return false;
		var useCam = getHitCam(cam);
		if (useCam == null || useCam.scroll == null) return false;
		return FlxG.mouse.overlaps(bg, useCam);
	}

	function set_selectedIndex(v:Int)
	{
		selectedIndex = v;
		if(selectedIndex < 0 || selectedIndex >= list.length) selectedIndex = -1;

		@:bypassAccessor selectedLabel = list[selectedIndex];
		text = (selectedLabel != null) ? selectedLabel : '';
		return selectedIndex;
	}

	function set_selectedLabel(v:String)
	{
		var id:Int = list.indexOf(v);
		if(id >= 0)
		{
			@:bypassAccessor selectedIndex = id;
			selectedLabel = v;
			text = selectedLabel;
		}
		else
		{
			@:bypassAccessor selectedIndex = -1;
			selectedLabel = null;
			text = '';
		}
		return selectedLabel;
	}

	var _items:Array<PsychUIDropDownItem> = [];
	public var curScroll:Int = 0;
	override function update(elapsed:Float)
	{
		var lastFocus = PsychUIInputText.focusOn;
		var hc = getHitCam();
		super.update(elapsed);
		if(FlxG.mouse.justPressed)
		{
			var overBtn:Bool = FlxG.mouse.overlaps(button, hc);
			var overHeader:Bool = FlxG.mouse.overlaps(behindText, hc);
			if(isListOpen && isPointOverListArea(hc) && !overBtn && !overHeader)
			{
				_draggingList = true;
				_didDragList = false;
				_dragStartY = FlxG.mouse.getScreenPosition(hc).y;
				_dragStartScroll = curScroll;
			}
			else if(overBtn #if android || overHeader #end)
			{
				_tapInText = false;
				if (overBtn) button.animation.play('pressed', true);
				if(lastFocus != this)
					PsychUIInputText.focusOn = this;
				else if(PsychUIInputText.focusOn == this)
					PsychUIInputText.focusOn = null;
			}
		}
		else if(FlxG.mouse.pressed && _draggingList && isListOpen)
		{
			var curY:Float = FlxG.mouse.getScreenPosition(hc).y;
			var dy:Float = _dragStartY - curY;
			if(Math.abs(dy) > 10)
				_didDragList = true;
			if(_didDragList)
			{
				var targetScroll:Int = _dragStartScroll + Math.round(dy / 22.0);
				if(targetScroll != curScroll)
					showDropDown(true, targetScroll, _curFilter);
			}
		}
		else if(FlxG.mouse.justReleased && _draggingList)
		{
			var shouldClick = !_didDragList && isListOpen;
			_draggingList = false;
			_didDragList = false;
			if(shouldClick)
			{
				for (item in _items)
				{
					if(item != null && item.visible && FlxG.mouse.overlaps(item.bg, hc))
					{
						if(item.onClick != null) item.onClick();
						break;
					}
				}
			}
		}
		else if(FlxG.mouse.released && button.animation.curAnim != null && button.animation.curAnim.name != 'normal') button.animation.play('normal', true);

		if(lastFocus != PsychUIInputText.focusOn)
		{
			showDropDown(PsychUIInputText.focusOn == this);
		}
		else if(PsychUIInputText.focusOn == this)
		{
			var wheel:Int = FlxG.mouse.wheel;
			if(FlxG.keys.justPressed.UP) wheel++;
			if(FlxG.keys.justPressed.DOWN) wheel--;
			if(wheel != 0) showDropDown(true, curScroll - wheel, _curFilter);
		}
	}

	public function showDropDown(vis:Bool = true, scroll:Int = 0, onlyAllowed:Array<String> = null)
	{
		isListOpen = vis;
		if(!vis)
		{
			text = selectedLabel;
			_curFilter = null;
			if (activeOpenMenu == this)
				activeOpenMenu = null;
		}
		else
		{
			activeOpenMenu = this;
		}

		if(vis)
		{
			var activeTotal = 0;
			for (item in _items)
			{
				if (onlyAllowed == null || onlyAllowed.contains(item.label))
					activeTotal++;
			}

			var startY:Float = behindText.y + behindText.height + 1;
			var availH:Float = FlxG.height - 10 - startY;
			var maxVis = Std.int(Math.max(4, Math.min(maxVisibleItems, Math.floor(availH / 20.0))));
			var maxScroll = Std.int(Math.max(0, activeTotal - maxVis));
			curScroll = Std.int(Math.max(0, Math.min(maxScroll, scroll)));

			var n = 0;
			for (item in _items)
			{
				var allowed:Bool = (onlyAllowed == null || onlyAllowed.contains(item.label));
				if(allowed)
				{
					var showItem = (n >= curScroll && n < curScroll + maxVis);
					setItemVisible(item, showItem);
					n++;
				}
				else setItemVisible(item, false);
			}

			var txtY:Float = startY;
			for (item in _items)
			{
				if(!item.visible) continue;
				item.setPositionDirect(behindText.x, txtY);
				txtY += item.height;
				item.forceNextUpdate = true;
			}
			var boxH = Math.max(20, txtY - behindText.y + 2);
			var bgBaseH:Float = (bg.frameHeight > 0) ? bg.frameHeight : 1.0;
			bg.scale.y = boxH / bgBaseH;
			bg.updateHitbox();

			// Render visual scrollbar thumb when list spans more than maxVis items
			if (_scrollTrack != null && _scrollThumb != null)
			{
				var listH:Float = txtY - startY;
				if (activeTotal > maxVis && listH > 12)
				{
					_scrollTrack.exists = true;
					_scrollTrack.visible = true;
					_scrollTrack.setPosition(behindText.x + _itemWidth - 6, startY);
					_scrollTrack.scale.set(1, listH);
					_scrollTrack.updateHitbox();

					var thumbH = Math.max(18, listH * (maxVis / activeTotal));
					var ratio:Float = (maxScroll > 0) ? (curScroll / maxScroll) : 0.0;
					_scrollThumb.exists = true;
					_scrollThumb.visible = true;
					_scrollThumb.setPosition(behindText.x + _itemWidth - 6, startY + ratio * (listH - thumbH));
					_scrollThumb.scale.set(1, thumbH);
					_scrollThumb.updateHitbox();

					// Ensure scrollbar stays on top of dropdown items
					remove(_scrollTrack, true);
					remove(_scrollThumb, true);
					add(_scrollTrack);
					add(_scrollThumb);
				}
				else
				{
					_scrollTrack.exists = false;
					_scrollTrack.visible = false;
					_scrollThumb.exists = false;
					_scrollThumb.visible = false;
				}
			}
		}
		else
		{
			curScroll = 0;
			for (item in _items)
				setItemVisible(item, false);

			if (_scrollTrack != null) { _scrollTrack.exists = false; _scrollTrack.visible = false; }
			if (_scrollThumb != null) { _scrollThumb.exists = false; _scrollThumb.visible = false; }

			var bgBaseH:Float = (bg.frameHeight > 0) ? bg.frameHeight : 1.0;
			bg.scale.y = 20.0 / bgBaseH;
			bg.updateHitbox();
		}
	}

	override public function destroy()
	{
		if (activeOpenMenu == this)
			activeOpenMenu = null;
		super.destroy();
	}

	static inline function setItemVisible(item:PsychUIDropDownItem, show:Bool)
	{
		// FlxSpriteGroup.set_visible only propagates to children when exists is true
		if (show)
		{
			item.exists = true;
			item.active = true;
			item.visible = true;
		}
		else
		{
			item.visible = false;
			item.active = false;
			item.exists = false;
		}
	}

	public var broadcastDropDownEvent:Bool = true;
	function clickedOn(num:Int, label:String)
	{
		selectedIndex = num;
		showDropDown(false);
		if (PsychUIInputText.focusOn == this)
			PsychUIInputText.focusOn = null;
		if(onSelect != null) onSelect(num, label);
		if(broadcastDropDownEvent) PsychUIEventHandler.event(CLICK_EVENT, this);
	}

	function addOption(option:String)
	{
		@:bypassAccessor list.push(option);
		var curID:Int = list.length - 1;
		var item = new PsychUIDropDownItem(1, 1, this._itemWidth);
		item.cameras = cameras;
		item.label = option;
		setItemVisible(item, false);
		item.onClick = function() clickedOn(curID, option);
		item.forceNextUpdate = true;
		_items.push(item);
		insert(1, item);
	}

	function set_list(v:Array<String>)
	{
		var selected:String = selectedLabel;
		showDropDown(false);

		for (item in _items)
		{
			remove(item, true);
			item.destroy();
		}

		_items = [];
		list = [];
		for (option in v)
			addOption(option);

		if(selectedLabel != null) selectedLabel = selected;
		return v;
	}
}

class PsychUIDropDownItem extends FlxSpriteGroup
{
	public var hoverStyle:UIStyleData = {
		bgColor: 0xFF0066FF,
		textColor: FlxColor.WHITE,
		bgAlpha: 1
	};
	public var normalStyle:UIStyleData = {
		bgColor: FlxColor.WHITE,
		textColor: FlxColor.BLACK,
		bgAlpha: 1
	};

	public var bg:FlxSprite;
	public var text:FlxText;
	public function new(x:Float = 0, y:Float = 0, width:Float = 100)
	{
		super(x, y);

		bg = new FlxSprite().makeGraphic(1, 1, FlxColor.WHITE);
		bg.setGraphicSize(width, 20);
		bg.updateHitbox();
		add(bg);

		text = new FlxText(0, 0, width, 8);
		text.color = FlxColor.BLACK;
		add(text);
	}

	public var onClick:Void->Void;
	public var forceNextUpdate:Bool = false;
	override function update(elapsed:Float)
	{
		super.update(elapsed);
		if(FlxG.mouse.justMoved || FlxG.mouse.justPressed || forceNextUpdate)
		{
			var hc = (cameras != null && cameras.length > 0 && cameras[0] != null && cameras[0].scroll != null) ? cameras[0] : camera;
			var overlapped:Bool = (FlxG.mouse.overlaps(bg, hc));

			var style = overlapped ? hoverStyle : normalStyle;
			if(bg.color != style.bgColor) bg.color = style.bgColor;
			if(text.color != style.textColor) text.color = style.textColor;
			if(bg.alpha != style.bgAlpha) bg.alpha = style.bgAlpha;
			forceNextUpdate = false;
		}
		
		text.x = bg.x;
		text.y = bg.y + bg.height/2 - text.height/2;
	}

	public function setPositionDirect(nx:Float, ny:Float)
	{
		@:bypassAccessor x = nx;
		@:bypassAccessor y = ny;
		if (bg != null) bg.setPosition(nx, ny);
		if (text != null)
		{
			text.x = nx;
			text.y = ny + (bg != null ? bg.height / 2 - text.height / 2 : 0);
		}
	}

	public var label(default, set):String;
	function set_label(v:String)
	{
		label = v;
		text.text = v;
		bg.scale.y = text.height + 6;
		bg.updateHitbox();
		return v;
	}
}