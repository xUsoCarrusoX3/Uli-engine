package online.substates;

import backend.MusicBeatSubstate;
import backend.ui.MiuixUI;
import backend.ui.MiuixUI.MiuixButton;
import backend.ui.MiuixUI.MiuixInputField;
import backend.ui.MiuixUI.MiuixSegmented;
import backend.ui.PsychUIInputText;
import flixel.FlxCamera;
import flixel.FlxG;
import flixel.FlxSprite;
import flixel.group.FlxGroup;
import flixel.text.FlxText;
import flixel.util.FlxColor;
import online.OnlineManager;
import online.OnlineServerExt;
import online.OnlineUiKit;

using StringTools;

class OnlineServerViewSubState extends MusicBeatSubstate
{
	static inline var PER_PAGE:Int = 4;

	var _camModal:FlxCamera;
	var _closing:Bool = false;

	var _mx:Float = 0;
	var _my:Float = 0;
	var _mw:Int = 820;
	var _mh:Int = 610;

	var _titleGroup:FlxGroup;
	var _tabsGroup:FlxGroup;
	var _rowsGroup:FlxGroup;
	var _detailGroup:FlxGroup;
	var _promptGroup:FlxGroup;

	var _searchField:MiuixInputField;
	var _noticeTxt:FlxText;
	var _pageTxt:FlxText;
	var _prevBtn:MiuixButton;
	var _nextBtn:MiuixButton;
	var _exportBtn:MiuixButton;

	var _activeTab:String = '';
	var _page:Int = 0;
	var _selectedRowId:String = '';
	var _pendingPromptAct:String = '';
	var _pendingPromptRef:String = '';
	var _promptField:MiuixInputField;

	var _prevOnViewUpdated:Dynamic->Void = null;
	var _prevOnRoomJoined:Void->Void = null;
	var _lastAvatarVer:Int = -1;

	var _detailRowKey:String = '';
	var _detailLines:Array<String> = [];
	var _detailScroll:Int = 0;
	var _detailMaxLines:Int = 10;
	var _detailMaxH:Float = 200;
	var _detailBoxX:Float = 0;
	var _detailBoxY:Float = 0;
	var _detailBoxW:Float = 0;
	var _detailBoxH:Float = 0;
	var _detailTxt:FlxText = null;
	var _detailHintTxt:FlxText = null;
	var _copyFeedbackTimer:Float = 0.0;

	public function new()
	{
		super();
	}

	override function create()
	{
		super.create();
		FlxG.mouse.visible = true;

		var wideCam = new backend.WidescreenUtil.WideHudCamera(0, 0, backend.WidescreenUtil.BASE_WIDTH, backend.WidescreenUtil.BASE_HEIGHT);
		wideCam.bgColor.alpha = 0;
		FlxG.cameras.add(wideCam, false);
		wideCam.ensureWideCentered();
		_camModal = wideCam;

		add(OnlineUiKit.makeModalBackdrop(FlxColor.BLACK, 0.78, _camModal));

		_mw = Std.int(Math.min(860, backend.WidescreenUtil.BASE_WIDTH - 48));
		_mh = Std.int(Math.min(620, backend.WidescreenUtil.BASE_HEIGHT - 40));
		_mx = (backend.WidescreenUtil.BASE_WIDTH - _mw) * 0.5;
		_my = (backend.WidescreenUtil.BASE_HEIGHT - _mh) * 0.5;
		var innerW:Int = _mw - 48;

		add(OnlineUiKit.makeGlassPanel(_mx, _my, _mw, _mh, 0xDA121622, 24, 0x4EFFFFFF, 1.15, false, _camModal));

		_titleGroup = new FlxGroup();
		add(_titleGroup);

		var closeBtn = OnlineUiKit.styleMiuixDangerSoft(new MiuixButton(_mx + _mw - 62, _my + 12, 38, 36, 'X', function() finish(),
			OnlineUiKit.ACCENT_RED_BG, OnlineUiKit.ACCENT_RED, OnlineUiKit.ACCENT_RED_TXT, 10, 14, _camModal), 12);
		add(closeBtn);

		_tabsGroup = new FlxGroup();
		add(_tabsGroup);

		_searchField = OnlineUiKit.styleGameInput(new MiuixInputField(_mx + 24, _my + 114, innerW - 208, 36, '', 'Filter / search...', 13, _camModal));
		_searchField.maxLength = 32;
		_searchField.onSubmit = function() refreshFromServer(true);
		add(_searchField);

		var searchBtn = OnlineUiKit.styleMiuixPrimary(new MiuixButton(_mx + _mw - 24 - 198, _my + 114, 94, 36, 'Search', function() refreshFromServer(true),
			OnlineUiKit.ACCENT_BLUE, OnlineUiKit.ACCENT_BLUE_HOVER, 0xFFFFFFFF, 12, 12, _camModal), 12);
		add(searchBtn);

		var reloadBtn = OnlineUiKit.styleMiuixSecondary(new MiuixButton(_mx + _mw - 24 - 96, _my + 114, 96, 36, 'Refresh', function() refreshFromServer(false),
			OnlineUiKit.BTN_SECONDARY, OnlineUiKit.BTN_SECONDARY_HOVER, OnlineUiKit.BTN_SECONDARY_TXT, 12, 12, _camModal), 12);
		add(reloadBtn);

		_rowsGroup = new FlxGroup();
		add(_rowsGroup);

		_detailGroup = new FlxGroup();
		add(_detailGroup);

		_noticeTxt = MiuixUI.makeText(_mx + 24, _my + _mh - 74, innerW, 'Loading...', 12, OnlineUiKit.ACCENT_CYAN, true, CENTER, _camModal);
		add(_noticeTxt);

		_prevBtn = OnlineUiKit.styleMiuixSecondary(new MiuixButton(_mx + 24, _my + _mh - 48, 90, 32, '< Prev', function()
		{
			if (_page > 0) { _page--; rebuildView(); }
		}, OnlineUiKit.BTN_SECONDARY, OnlineUiKit.BTN_SECONDARY_HOVER, OnlineUiKit.BTN_SECONDARY_TXT, 11, 12, _camModal), 11);
		add(_prevBtn);

		_pageTxt = MiuixUI.makeText(_mx + 124, _my + _mh - 40, innerW - 248, '', 12, OnlineUiKit.TXT_SECONDARY, true, CENTER, _camModal);
		add(_pageTxt);

		_nextBtn = OnlineUiKit.styleMiuixSecondary(new MiuixButton(_mx + _mw - 24 - 90, _my + _mh - 48, 90, 32, 'Next >', function()
		{
			_page++;
			rebuildView();
		}, OnlineUiKit.BTN_SECONDARY, OnlineUiKit.BTN_SECONDARY_HOVER, OnlineUiKit.BTN_SECONDARY_TXT, 11, 12, _camModal), 11);
		add(_nextBtn);

		_exportBtn = OnlineUiKit.styleMiuixSuccess(new MiuixButton(_mx + _mw - 24 - 210, _my + _mh - 48, 110, 32, 'Export All', function()
		{
			exportRowsToDisk();
		}, OnlineUiKit.ACCENT_GREEN, OnlineUiKit.ACCENT_GREEN, 0xFFFFFFFF, 11, 12, _camModal), 11);
		_exportBtn.visible = false;
		add(_exportBtn);

		_promptGroup = new FlxGroup();
		_promptGroup.visible = false;
		_promptGroup.active = false;
		add(_promptGroup);

		_prevOnViewUpdated = OnlineServerExt.onUiViewUpdated;
		_prevOnRoomJoined = OnlineManager.onRoomJoined;
		OnlineServerExt.onUiViewUpdated = function(_data:Dynamic)
		{
			if (!exists || !alive || _closing) return;
			rebuildView();
		};
		OnlineManager.onRoomJoined = function()
		{
			if (_closing) return;
			_closing = true;
			PsychUIInputText.focusOn = null;
			OnlineServerExt.onUiViewUpdated = _prevOnViewUpdated;
			OnlineManager.onRoomJoined = _prevOnRoomJoined;
			if (FlxG.sound.music != null) FlxG.sound.music.volume = 1;
			backend.MusicBeatState.switchState(new online.states.OnlineRoomState());
		};

		refreshFromServer(true);
	}

	function refreshFromServer(resetPage:Bool)
	{
		if (resetPage) _page = 0;
		var q = _searchField != null && _searchField.text != null ? _searchField.text.trim() : '';
		OnlineServerExt.requestUiView(_activeTab, q);
	}

	function rebuildView()
	{
		var data = OnlineServerExt.srvViewData;
		if (data == null) return;
		_lastAvatarVer = online.OnlineAvatarManager.version;

		_titleGroup.clear();
		_tabsGroup.clear();
		_rowsGroup.clear();
		_detailGroup.clear();

		var innerW:Int = _mw - 48;
		var titleTxt = data.title != null ? Std.string(data.title) : 'Server View';
		_titleGroup.add(MiuixUI.makeText(_mx + 24, _my + 18, innerW - 60, titleTxt, 21, OnlineUiKit.TXT_PRIMARY, true, LEFT, _camModal));

		if (data.activeTab != null) _activeTab = Std.string(data.activeTab);

		if (_noticeTxt != null)
		{
			var nt = data.notice != null ? Std.string(data.notice) : '';
			_noticeTxt.text = nt;
			_noticeTxt.color = OnlineUiKit.ACCENT_BLUE_TXT;
		}

		// dynamic tabs
		var tabLabels:Array<String> = [];
		var tabIds:Array<String> = [];
		var activeIdx = 0;
		if (Std.isOfType(data.tabs, Array))
		{
			var rawTabs:Array<Dynamic> = cast data.tabs;
			for (i in 0...rawTabs.length)
			{
				var tb = rawTabs[i];
				if (tb == null) continue;
				var id = tb.id != null ? Std.string(tb.id) : Std.string(i);
				tabIds.push(id);
				tabLabels.push(tb.label != null ? Std.string(tb.label) : id);
				if (id == _activeTab) activeIdx = tabIds.length - 1;
			}
		}
		if (tabLabels.length > 0)
		{
			_tabsGroup.add(OnlineUiKit.makeGlassPanel(_mx + 24, _my + 68, innerW, 38, 0x20FFFFFF, 14, 0x2EFFFFFF, 1.0, false, _camModal));
			var seg = OnlineUiKit.themeSegmented(new MiuixSegmented(_mx + 26, _my + 70, innerW - 4, 34, tabLabels, activeIdx, function(idx:Int)
			{
				if (idx >= 0 && idx < tabIds.length)
				{
					_activeTab = tabIds[idx];
					_selectedRowId = '';
					_page = 0;
					refreshFromServer(true);
				}
			}, 11, _camModal));
			_tabsGroup.add(seg);
		}

		// dynamic rows
		var rawRows:Array<Dynamic> = Std.isOfType(data.rows, Array) ? cast data.rows : [];
		var totalPages = Std.int(Math.max(1, Math.ceil(rawRows.length / PER_PAGE)));
		if (_page >= totalPages) _page = totalPages - 1;
		if (_page < 0) _page = 0;

		if (_prevBtn != null) _prevBtn.visible = totalPages > 1 && _page > 0;
		if (_nextBtn != null) _nextBtn.visible = totalPages > 1 && _page < totalPages - 1;
		if (_exportBtn != null)
		{
			var canExport:Bool = (data.exportable == true && rawRows.length > 0);
			_exportBtn.visible = canExport;
			if (canExport && data.exportLabel != null)
			{
				var exLbl = Std.string(data.exportLabel).trim();
				if (exLbl.length > 0) _exportBtn.setText(exLbl);
			}
		}
		if (_pageTxt != null) _pageTxt.text = rawRows.length > 0 ? '${_page + 1} / $totalPages' : '0 / 0';

		var hasDetailSplit = (_selectedRowId.length > 0);
		var listW:Int = hasDetailSplit ? Std.int(innerW * 0.62) : innerW;
		var detailW:Int = innerW - listW - 12;

		if (rawRows.length == 0)
		{
			_rowsGroup.add(MiuixUI.makeText(_mx + 24, _my + 260, innerW, 'No entries.', 15, OnlineUiKit.TXT_SECONDARY, false, CENTER, _camModal));
			return;
		}

		var startIdx = _page * PER_PAGE;
		var endIdx = Std.int(Math.min(rawRows.length, startIdx + PER_PAGE));
		var startY:Float = _my + 162;
		var rowH = 84;
		var gap = 10;

		var selectedRow:Dynamic = null;
		for (r in rawRows)
		{
			if (r != null && r.id != null && Std.string(r.id) == _selectedRowId)
			{
				selectedRow = r;
				break;
			}
		}

		for (i in startIdx...endIdx)
		{
			var r = rawRows[i];
			if (r == null) continue;
			var rid:String = r.id != null ? Std.string(r.id) : Std.string(i);
			var ry:Float = startY + (i - startIdx) * (rowH + gap);
			var isSel = (rid == _selectedRowId);
			_rowsGroup.add(OnlineUiKit.makeGlassPanel(_mx + 24, ry, listW, rowH, isSel ? 0x46277AF7 : 0x1AFFFFFF, 14, isSel ? 0x9060A5FA : 0x2CFFFFFF, 1.0, false, _camModal));

			var rTitle = r.title != null ? Std.string(r.title) : rid;
			var rSub = r.subtitle != null ? Std.string(r.subtitle) : '';
			var acts:Array<Dynamic> = Std.isOfType(r.actions, Array) ? cast r.actions : [];
			var actAreaW = 78;
			for (act in acts)
			{
				if (act == null) continue;
				var albl = act.label != null ? Std.string(act.label) : (act.id != null ? Std.string(act.id) : '');
				actAreaW += Std.int(Math.min(122, Math.max(76, albl.length * 8 + 18))) + 6;
			}
			var rAvHash:String = (r.avatarHash != null) ? Std.string(r.avatarHash).trim() : '';
			var rAvPend = (r.avatarPending == true);
			var hasThumb:Bool = (rAvHash.length > 0 && r.avatarUrl != null);
			var textLeftPad:Float = hasThumb ? 74 : 0;
			var txtW = Std.int(Math.max(80, listW - actAreaW - 22 - textLeftPad));

			if (hasThumb)
			{
				var rAvUrl = Std.string(r.avatarUrl);
				var isWideImg:Bool = (r.imageMode == 'wide');
				var useDirectUrl:Bool = isWideImg || (r.avatarDirect == true);
				var avBmp = useDirectUrl
					? online.OnlineAvatarManager.getCustomUrlBitmap('img_' + rid, rAvUrl, rAvHash)
					: online.OnlineAvatarManager.getBitmap(rid, rAvHash, rAvPend);
				var thumbCx:Float = _mx + 24 + 42;
				var thumbCy = ry + rowH * 0.5;
				var tCol:Int = isWideImg ? 0xFFF59E0B : (rAvPend ? 0xFFF59E0B : OnlineUiKit.ACCENT_CYAN);
				if (avBmp != null)
					_rowsGroup.add(online.OnlineAvatarManager.makeSquirclePhotoSprite(thumbCx, thumbCy, 62, avBmp, 'srv_' + rid + '_' + rAvHash, tCol, OnlineUiKit.BG_CARD, _camModal));
				else
					_rowsGroup.add(online.OnlineAvatarManager.makeSquircleFrame(thumbCx, thumbCy, 62, tCol, OnlineUiKit.BG_CARD, _camModal));
			}

			var titleTxtObj = MiuixUI.makeText(_mx + 36 + textLeftPad, ry + 11, txtW, '', 14, OnlineUiKit.TXT_PRIMARY, true, LEFT, _camModal);
			OnlineUiKit.fitTextToBox(titleTxtObj, txtW, rTitle, true, 0);
			_rowsGroup.add(titleTxtObj);

			var subTxtObj = MiuixUI.makeText(_mx + 36 + textLeftPad, ry + 35, txtW, '', 11, OnlineUiKit.TXT_SECONDARY, false, LEFT, _camModal);
			OnlineUiKit.fitTextToBox(subTxtObj, txtW, rSub, false, rowH - 42);
			_rowsGroup.add(subTxtObj);

			var bx:Float = _mx + 24 + listW - 8;
			var detBtn = OnlineUiKit.styleMiuixSecondary(new MiuixButton(bx - 66, ry + 23, 66, 36, isSel ? 'Hide' : 'Info', function()
			{
				_selectedRowId = isSel ? '' : rid;
				_detailScroll = 0;
				_copyFeedbackTimer = 0;
				rebuildView();
			}, OnlineUiKit.BTN_SECONDARY, OnlineUiKit.BTN_SECONDARY_HOVER, OnlineUiKit.BTN_SECONDARY_TXT, 11, 10, _camModal), 10);
			_rowsGroup.add(detBtn);
			bx -= 74;

			var aIdx = acts.length - 1;
			while (aIdx >= 0)
			{
				var act = acts[aIdx];
				aIdx--;
				if (act == null) continue;
				var aid = act.id != null ? Std.string(act.id) : '';
				var albl = act.label != null ? Std.string(act.label) : aid;
				var aprompt = act.prompt != null ? Std.string(act.prompt) : '';
				var akind = act.kind != null ? Std.string(act.kind) : '';

				var btnW = Std.int(Math.min(122, Math.max(76, albl.length * 8 + 18)));
				bx -= btnW;
				var ab = new MiuixButton(bx, ry + 23, btnW, 36, albl, function()
				{
					FlxG.sound.play(Paths.sound('confirmMenu'), 0.55);
					if (aprompt.length > 0)
						openPrompt(aid, rid, aprompt);
					else
					{
						var q = _searchField != null && _searchField.text != null ? _searchField.text.trim() : '';
						OnlineServerExt.sendUiAct(aid, rid, '', _activeTab, q);
					}
				}, OnlineUiKit.ACCENT_BLUE, OnlineUiKit.ACCENT_BLUE_HOVER, 0xFFFFFFFF, 11, 10, _camModal);
				if (akind == 'danger') OnlineUiKit.styleMiuixDangerSoft(ab, 10);
				else if (akind == 'ok') OnlineUiKit.styleMiuixSuccess(ab, 10);
				else if (akind == 'muted') OnlineUiKit.styleMiuixSecondary(ab, 10);
				else OnlineUiKit.styleMiuixPrimary(ab, 10);
				_rowsGroup.add(ab);
				bx -= 6;
			}
		}

		_detailTxt = null;
		_detailHintTxt = null;
		if (selectedRow != null)
		{
			var dx:Float = _mx + 24 + listW + 12;
			var dh:Int = PER_PAGE * (rowH + gap) - gap;
			_detailBoxX = dx;
			_detailBoxY = startY;
			_detailBoxW = detailW;
			_detailBoxH = dh;
			_detailGroup.add(OnlineUiKit.makeGlassPanel(dx, startY, detailW, dh, 0x20FFFFFF, 16, 0x2EFFFFFF, 1.0, false, _camModal));
			var selTitle = selectedRow.title != null ? Std.string(selectedRow.title) : '';
			var selSub = selectedRow.subtitle != null ? Std.string(selectedRow.subtitle) : '';
			var detStr = selectedRow.detail != null ? Std.string(selectedRow.detail) : '';
			var selTitleObj = MiuixUI.makeText(dx + 12, startY + 11, detailW - 24, '', 13, OnlineUiKit.ACCENT_CYAN, true, LEFT, _camModal);
			OnlineUiKit.fitTextToBox(selTitleObj, detailW - 24, selTitle, false, 36);
			_detailGroup.add(selTitleObj);
			var detTextY = Math.max(startY + 38, startY + 11 + OnlineUiKit.getLogicalTextHeight(selTitleObj) + 8);
			var selAvHash:String = (selectedRow.avatarHash != null) ? Std.string(selectedRow.avatarHash).trim() : '';
			if (selAvHash.length > 0 && selectedRow.avatarUrl != null)
			{
				var selUid:String = selectedRow.id != null ? Std.string(selectedRow.id) : '';
				var selUrl = Std.string(selectedRow.avatarUrl);
				var isWideImg:Bool = (selectedRow.imageMode == 'wide');
				var useDirectUrl:Bool = isWideImg || (selectedRow.avatarDirect == true);
				var selPend = (selectedRow.avatarPending == true);
				var selBmp = useDirectUrl
					? online.OnlineAvatarManager.getCustomUrlBitmap('img_' + selUid, selUrl, selAvHash)
					: online.OnlineAvatarManager.getBitmap(selUid, selAvHash, selPend);
				var pCol:Int = (isWideImg || selPend) ? 0xFFF59E0B : OnlineUiKit.ACCENT_CYAN;
				if (isWideImg)
				{
					var boxW = Std.int(Math.min(detailW - 24, 240));
					var boxH = 132;
					var boxX:Float = dx + Math.floor((detailW - boxW) * 0.5);
					var boxY:Float = detTextY;
					_detailGroup.add(OnlineUiKit.makeGlassPanel(boxX, boxY, boxW, boxH, 0xFF0B101E, 10, pCol, 1.4, false, _camModal));
					if (selBmp != null)
					{
						var evSpr = new FlxSprite(0, 0).loadGraphic(selBmp, false, 0, 0, false, 'srvimg_' + selUid + '_' + selAvHash);
						var sc = Math.min((boxW - 10) / Math.max(1, selBmp.width), (boxH - 10) / Math.max(1, selBmp.height));
						evSpr.scale.set(sc, sc);
						evSpr.updateHitbox();
						evSpr.setPosition(boxX + (boxW - evSpr.width) * 0.5, boxY + (boxH - evSpr.height) * 0.5);
						evSpr.antialiasing = true;
						evSpr.scrollFactor.set();
						evSpr.cameras = [_camModal];
						_detailGroup.add(evSpr);
					}
					else
					{
						_detailGroup.add(MiuixUI.makeText(boxX, boxY + 54, boxW, 'Loading image...', 11, OnlineUiKit.TXT_MUTED, false, CENTER, _camModal));
					}
					detTextY = boxY + boxH + 8;
				}
				else
				{
					var avCenterY:Float = detTextY + 56;
					if (selBmp != null)
						_detailGroup.add(online.OnlineAvatarManager.makeSquirclePhotoSprite(dx + detailW * 0.5, avCenterY, 108, selBmp, 'srvbig_' + selUid + '_' + selAvHash, pCol, 0xFF0A0D18, _camModal));
					else
						_detailGroup.add(online.OnlineAvatarManager.makeSquircleFrame(dx + detailW * 0.5, avCenterY, 108, pCol, 0xFF0A0D18, _camModal));
					detTextY = avCenterY + 60;
				}
			}
			_detailMaxH = Math.max(24, (startY + dh - 50) - detTextY);
			_detailTxt = MiuixUI.makeText(dx + 12, detTextY, detailW - 24, '', 11, OnlineUiKit.TXT_PRIMARY, false, LEFT, _camModal);
			_detailTxt.wordWrap = false;
			_detailTxt.autoSize = false;
			_detailGroup.add(_detailTxt);

			var rowKey = _selectedRowId + '|' + detStr.length;
			if (_detailRowKey != rowKey)
			{
				_detailRowKey = rowKey;
				_detailScroll = 0;
			}
			_detailLines = OnlineUiKit.wrapTextToLines(_detailTxt, detailW - 24, detStr);

			_detailHintTxt = MiuixUI.makeText(dx + 12, startY + dh - 36, detailW - 144, '', 11, 0xFF4AE886, true, LEFT, _camModal);
			_detailGroup.add(_detailHintTxt);
			renderDetailSlice();

			var copyBtn = OnlineUiKit.styleMiuixPrimary(new MiuixButton(dx + detailW - 124, startY + dh - 44, 112, 34, 'Copy Report', function()
			{
				var fullCopy:String = selTitle;
				if (selSub.length > 0) fullCopy += '\n' + selSub;
				if (detStr.length > 0) fullCopy += '\n\n' + detStr;
				var ok:Bool = OnlineUiKit.copyTextToClipboard(fullCopy);
				FlxG.sound.play(Paths.sound('scrollMenu'), 0.5);
				_copyFeedbackTimer = 2.5;
				if (_detailHintTxt != null)
				{
					_detailHintTxt.color = ok ? 0xFF4AE886 : OnlineUiKit.ACCENT_RED_TXT;
					_detailHintTxt.text = ok ? 'Copied (${fullCopy.length})!' : 'Clipboard error';
				}
			}, OnlineUiKit.ACCENT_BLUE, OnlineUiKit.ACCENT_BLUE_HOVER, 0xFFFFFFFF, 11, 10, _camModal), 10);
			_detailGroup.add(copyBtn);
		}
		else
		{
			_detailRowKey = '';
			_detailLines = [];
			_detailScroll = 0;
		}
	}

	function renderDetailSlice()
	{
		if (_detailTxt == null) return;
		if (_detailLines == null || _detailLines.length == 0)
		{
			_detailTxt.text = '';
			_detailMaxLines = 1;
			return;
		}
		var total:Int = _detailLines.length;
		if (_detailScroll < 0) _detailScroll = 0;
		if (_detailScroll >= total) _detailScroll = total - 1;

		var shown:Array<String> = [];
		var idx:Int = _detailScroll;
		while (idx < total)
		{
			shown.push(_detailLines[idx]);
			_detailTxt.text = shown.join('\n');
			if (shown.length > 1 && OnlineUiKit.getLogicalTextHeight(_detailTxt) > _detailMaxH)
			{
				shown.pop();
				break;
			}
			idx++;
		}
		_detailMaxLines = Std.int(Math.max(1, shown.length));
		// if scrolled past the end due to variable blank lines, pull back while staying within _detailMaxH
		if (idx >= total && _detailScroll > 0)
		{
			while (_detailScroll > 0)
			{
				var testShown:Array<String> = _detailLines.slice(_detailScroll - 1);
				_detailTxt.text = testShown.join('\n');
				if (OnlineUiKit.getLogicalTextHeight(_detailTxt) <= _detailMaxH)
				{
					_detailScroll--;
					shown = testShown;
				}
				else break;
			}
		}
		_detailTxt.text = shown.join('\n');

		if (_detailHintTxt != null && _copyFeedbackTimer <= 0)
		{
			if (total > shown.length)
			{
				var firstLine:Int = _detailScroll + 1;
				var lastLine:Int = _detailScroll + shown.length;
				_detailHintTxt.color = OnlineUiKit.TXT_MUTED;
				_detailHintTxt.text = 'Lines $firstLine-$lastLine / $total  (Wheel)';
			}
			else
			{
				_detailHintTxt.text = '';
			}
		}
	}

	function openPrompt(actId:String, refId:String, promptTitle:String)
	{
		_pendingPromptAct = actId;
		_pendingPromptRef = refId;
		_promptGroup.clear();
		_promptGroup.visible = true;
		_promptGroup.active = true;

		_promptGroup.add(OnlineUiKit.makeModalBackdrop(FlxColor.BLACK, 0.65, _camModal));

		var pw = 460;
		var ph = 200;
		var px = (backend.WidescreenUtil.BASE_WIDTH - pw) * 0.5;
		var py = (backend.WidescreenUtil.BASE_HEIGHT - ph) * 0.5;
		_promptGroup.add(OnlineUiKit.makeGlassPanel(px, py, pw, ph, 0xE2121622, 20, 0x52FFFFFF, 1.15, false, _camModal));
		_promptGroup.add(MiuixUI.makeText(px + 20, py + 18, pw - 40, promptTitle, 14, OnlineUiKit.TXT_PRIMARY, true, LEFT, _camModal));

		_promptField = OnlineUiKit.styleGameInput(new MiuixInputField(px + 20, py + 54, pw - 40, 42, '', 'Enter text...', 13, _camModal));
		_promptField.maxLength = 220;
		_promptField.onSubmit = function() confirmPrompt();
		_promptGroup.add(_promptField);

		var okBtn = OnlineUiKit.styleMiuixDangerSoft(new MiuixButton(px + 20, py + 122, 200, 40, 'Confirm', function() confirmPrompt(),
			OnlineUiKit.ACCENT_RED_BG, OnlineUiKit.ACCENT_RED, OnlineUiKit.ACCENT_RED_TXT, 13, 12, _camModal), 12);
		_promptGroup.add(okBtn);

		var cancelBtn = OnlineUiKit.styleMiuixSecondary(new MiuixButton(px + pw - 220, py + 122, 200, 40, 'Cancel', function() closePrompt(),
			OnlineUiKit.BTN_SECONDARY, OnlineUiKit.BTN_SECONDARY_HOVER, OnlineUiKit.BTN_SECONDARY_TXT, 13, 12, _camModal), 12);
		_promptGroup.add(cancelBtn);
	}

	function confirmPrompt()
	{
		PsychUIInputText.focusOn = null;
		var val = _promptField != null && _promptField.text != null ? _promptField.text.trim() : '';
		var q = _searchField != null && _searchField.text != null ? _searchField.text.trim() : '';
		var act = _pendingPromptAct;
		var ref = _pendingPromptRef;
		closePrompt();
		if (act.length > 0)
			OnlineServerExt.sendUiAct(act, ref, val, _activeTab, q);
	}

	function closePrompt()
	{
		PsychUIInputText.focusOn = null;
		_pendingPromptAct = '';
		_pendingPromptRef = '';
		_promptGroup.clear();
		_promptGroup.visible = false;
		_promptGroup.active = false;
	}

	function exportRowsToDisk()
	{
		#if sys
		var data = OnlineServerExt.srvViewData;
		var rawRows:Array<Dynamic> = (data != null && Std.isOfType(data.rows, Array)) ? cast data.rows : [];
		if (rawRows.length == 0)
		{
			if (_noticeTxt != null) { _noticeTxt.color = OnlineUiKit.ACCENT_RED_TXT; _noticeTxt.text = 'No items to export.'; }
			return;
		}
		try
		{
			var d = Date.now();
			inline function p2(n:Int):String return n < 10 ? ('0' + n) : Std.string(n);
			var stamp = '${d.getFullYear()}-${p2(d.getMonth() + 1)}-${p2(d.getDate())}_${p2(d.getHours())}-${p2(d.getMinutes())}-${p2(d.getSeconds())}';

			var baseDir = '';
			#if windows
			var userProf:String = Sys.getEnv('USERPROFILE');
			if (userProf != null && userProf.trim().length > 0)
			{
				var desk = userProf.trim().replace('\\', '/') + '/Desktop';
				if (sys.FileSystem.exists(desk) && sys.FileSystem.isDirectory(desk))
					baseDir = desk + '/uli_exports';
			}
			#end
			if (baseDir.length == 0)
				baseDir = mobile.StorageUtil.getStorageDirectory() + 'uli_exports';

			var outDir = baseDir + '/export_' + stamp;
			if (!sys.FileSystem.exists(baseDir)) sys.FileSystem.createDirectory(baseDir);
			if (!sys.FileSystem.exists(outDir)) sys.FileSystem.createDirectory(outDir);

			var safeFileRe = ~/[^A-Za-z0-9._-]+/g;
			var exported:Array<Dynamic> = [];
			for (i in 0...rawRows.length)
			{
				var r = rawRows[i];
				if (r == null) continue;
				var rid:String = (r.id != null) ? Std.string(r.id) : ('item_' + i);
				var title:String = (r.title != null) ? Std.string(r.title) : rid;
				var sub:String = (r.subtitle != null) ? Std.string(r.subtitle) : '';
				var detail:String = (r.detail != null) ? Std.string(r.detail) : '';
				exported.push({id: rid, title: title, subtitle: sub, detail: detail});

				var safeId = safeFileRe.replace(rid, '_');
				if (safeId.length == 0) safeId = 'item_' + i;
				var txtContent = 'ID: $rid\nTitle: $title\nMeta: $sub\n\n--- Details ---\n$detail\n';
				sys.io.File.saveContent('$outDir/${p2(i + 1)}_$safeId.txt', txtContent);
			}
			sys.io.File.saveContent('$outDir/all_items.json', haxe.Json.stringify({exportedAt: stamp, count: exported.length, items: exported}, '  '));
			FlxG.sound.play(Paths.sound('confirmMenu'), 0.6);
			if (_noticeTxt != null)
			{
				_noticeTxt.color = 0xFF4AE886;
				_noticeTxt.text = 'Exported ${exported.length} items -> $outDir';
			}
		}
		catch (e:Dynamic)
		{
			if (_noticeTxt != null)
			{
				_noticeTxt.color = OnlineUiKit.ACCENT_RED_TXT;
				_noticeTxt.text = 'Export failed: $e';
			}
		}
		#else
		if (_noticeTxt != null) { _noticeTxt.color = OnlineUiKit.ACCENT_RED_TXT; _noticeTxt.text = 'Export unavailable on this platform.'; }
		#end
	}

	function finish()
	{
		if (_closing) return;
		_closing = true;
		PsychUIInputText.focusOn = null;
		OnlineServerExt.onUiViewUpdated = _prevOnViewUpdated;
		OnlineManager.onRoomJoined = _prevOnRoomJoined;
		close();
	}

	override function destroy()
	{
		PsychUIInputText.focusOn = null;
		OnlineServerExt.onUiViewUpdated = _prevOnViewUpdated;
		OnlineManager.onRoomJoined = _prevOnRoomJoined;
		if (_camModal != null)
		{
			FlxG.cameras.remove(_camModal, true);
			_camModal = null;
		}
		super.destroy();
	}

	override function update(elapsed:Float)
	{
		super.update(elapsed);
		OnlineManager.poll();
		if (_copyFeedbackTimer > 0)
		{
			_copyFeedbackTimer -= elapsed;
			if (_copyFeedbackTimer <= 0)
				renderDetailSlice();
		}
		if (_lastAvatarVer != online.OnlineAvatarManager.version)
			rebuildView();
		if (PsychUIInputText.focusOn != null) return;
		if (_detailTxt != null && _detailLines != null && _detailLines.length > 1 && (_promptGroup == null || !_promptGroup.visible))
		{
			var wheel:Int = MiuixUI.getPointerWheel();
			if (wheel != 0)
			{
				var p = MiuixUI.getPointerPos(_camModal);
				if (MiuixUI.pointInRect(p.x, p.y, _detailBoxX, _detailBoxY, _detailBoxW, _detailBoxH))
				{
					_detailScroll -= wheel * 2;
					renderDetailSlice();
				}
			}
			else if (FlxG.keys.justPressed.UP)
			{
				_detailScroll -= 2;
				renderDetailSlice();
			}
			else if (FlxG.keys.justPressed.DOWN)
			{
				_detailScroll += 2;
				renderDetailSlice();
			}
		}
		if (FlxG.keys.justPressed.ESCAPE #if android || FlxG.android.justReleased.BACK #end)
		{
			FlxG.sound.play(Paths.sound('cancelMenu'), 0.5);
			if (_promptGroup != null && _promptGroup.visible) closePrompt();
			else finish();
		}
	}
}
