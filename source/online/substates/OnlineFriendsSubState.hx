package online.substates;

import backend.Language;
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
import objects.HealthIcon;
import online.OnlineManager;
import online.OnlineUiKit;

using StringTools;

class OnlineFriendsSubState extends MusicBeatSubstate
{
	var _inRoom:Bool;
	var _onClosed:Void->Void;
	var _onOpenAuth:Void->Void;
	var _camModal:FlxCamera;
	var _closing:Bool = false;

	var _tabIndex:Int = 0; // 0 = friends, 1 = requests
	var _page:Int = 0;
	static inline final PER_PAGE:Int = 4;

	var _guestGroup:FlxGroup;
	var _mainGroup:FlxGroup;
	var _rowsGroup:FlxGroup;

	var _addField:MiuixInputField;
	var _tabSeg:MiuixSegmented;
	var _noticeTxt:FlxText;
	var _pageTxt:FlxText;
	var _prevBtn:MiuixButton;
	var _nextBtn:MiuixButton;

	var _mx:Float = 0;
	var _my:Float = 0;
	var _mw:Int = 640;
	var _mh:Int = 560;

	var _prevOnFriendsUpdated:Void->Void = null;
	var _prevOnFriendNotice:Bool->String->Void = null;
	var _lastAvatarVer:Int = -1;

	inline static function tr(key:String, def:String, ?vals:Array<Dynamic>):String
		return Language.getPhrase(key, def, vals);

	static function formatLastSeen(f:online.OnlineManager.OnlineFriendEntry):String
	{
		if (f == null) return '';
		if (f.status != 'offline')
			return tr('online_last_seen_now', 'Last seen: Now');
		var sec = -1;
		if (f.lastSeenAgoSec != null && f.lastSeenAgoSec >= 0 && (f.lastSeenAt == null || f.lastSeenAt > 0))
		{
			var extra:Int = (OnlineManager.friendsUpdatedAt > 0) ? Std.int(Math.max(0, haxe.Timer.stamp() - OnlineManager.friendsUpdatedAt)) : 0;
			sec = f.lastSeenAgoSec + extra;
		}
		else if (f.lastSeenAt != null && f.lastSeenAt > 0)
		{
			sec = Std.int(Math.max(0, (Date.now().getTime() - f.lastSeenAt) / 1000.0));
		}
		if (sec < 0)
			return tr('online_last_seen_unknown', 'Last seen: --');
		if (sec < 60)
			return tr('online_last_seen_just_now', 'Last seen: <1m ago');
		if (sec < 3600)
			return tr('online_last_seen_mins', 'Last seen: {1}m ago', [Std.string(Std.int(sec / 60))]);
		if (sec < 86400)
			return tr('online_last_seen_hours', 'Last seen: {1}h ago', [Std.string(Std.int(sec / 3600))]);
		if (sec < 2592000)
			return tr('online_last_seen_days', 'Last seen: {1}d ago', [Std.string(Std.int(sec / 86400))]);
		return tr('online_last_seen_months', 'Last seen: {1}mo ago', [Std.string(Std.int(sec / 2592000))]);
	}

	public function new(inRoom:Bool = false, ?onClosed:Void->Void, ?onOpenAuth:Void->Void)
	{
		super();
		_inRoom = inRoom;
		_onClosed = onClosed;
		_onOpenAuth = onOpenAuth;
	}

	override function create()
	{
		super.create();
		FlxG.mouse.visible = true;

		#if mobile
		if (touchPad != null)
		{
			touchPad.visible = false;
			touchPad.active = false;
		}
		#end

		_camModal = new FlxCamera();
		_camModal.bgColor.alpha = 0;
		FlxG.cameras.add(_camModal, false);

		var backdrop = new FlxSprite().makeGraphic(1, 1, FlxColor.BLACK);
		backdrop.scale.set(FlxG.width, FlxG.height);
		backdrop.updateHitbox();
		backdrop.alpha = OnlineUiKit.isDarkMode ? 0.62 : 0.34;
		backdrop.scrollFactor.set();
		backdrop.cameras = [_camModal];
		add(backdrop);

		_mw = Std.int(Math.min(FlxG.width - 60, 640));
		_mh = Std.int(Math.min(FlxG.height - 60, 560));
		_mx = Math.floor((FlxG.width - _mw) * 0.5);
		_my = Math.floor((FlxG.height - _mh) * 0.5);
		var innerW:Int = _mw - 52;

		add(OnlineUiKit.makeGlassPanel(_mx, _my, _mw, _mh, 0xD8121622, 24, 0x4EFFFFFF, 1.15, false, _camModal));
		add(OnlineUiKit.makeDivider(_mx + 24, _my + 60, _mw - 48, OnlineUiKit.BORDER_SUBTLE, _camModal));
		add(MiuixUI.makeText(_mx + 26, _my + 18, innerW - 146, _inRoom ? tr('online_invite_friends_title', 'Invite Friends') : tr('online_friends_title', 'Friends'), 21, OnlineUiKit.TXT_PRIMARY, true, LEFT, _camModal));

		var onlineCnt = 0;
		for (fr in OnlineManager.friends) if (fr != null && fr.status != 'offline') onlineCnt++;
		var onPill = OnlineUiKit.makePill(_mx + _mw - 178, _my + 20, 96, 24, '$onlineCnt Online', OnlineUiKit.ACCENT_GREEN_BG, 0, OnlineUiKit.ACCENT_GREEN_TXT, 10, _camModal);
		add(onPill.bg);
		add(onPill.txt);

		var closeBtn = OnlineUiKit.styleMiuixSecondary(new MiuixButton(_mx + _mw - 64, _my + 14, 38, 36, 'X', function() finish(),
			OnlineUiKit.BTN_SECONDARY, OnlineUiKit.BTN_SECONDARY_HOVER, OnlineUiKit.BTN_SECONDARY_TXT, 12, 14, _camModal), 12);
		add(closeBtn);

		// guest prompt (when not signed in)
		_guestGroup = new FlxGroup();
		add(_guestGroup);

		_guestGroup.add(OnlineUiKit.makeGlassPanel(_mx + 26, _my + 86, innerW, 210, 0x22FFFFFF, 16, 0x2AFFFFFF, 1.0, false, _camModal));
		_guestGroup.add(MiuixUI.makeText(_mx + 44, _my + 114, innerW - 36, tr('online_friends_guest_title', 'Sign in to use Friends'), 20, OnlineUiKit.TXT_PRIMARY, true, CENTER, _camModal));
		_guestGroup.add(MiuixUI.makeText(_mx + 44, _my + 150, innerW - 36, tr('online_friends_guest_body', 'Create a free account to add friends, see when they are online, and invite them to your room.'), 13, OnlineUiKit.TXT_SECONDARY, false, CENTER, _camModal));

		var goAuthBtn = OnlineUiKit.styleMiuixPrimary(new MiuixButton(_mx + 130, _my + 226, innerW - 208, 46, tr('online_account_title', 'Account'), function()
		{
			var openAuth = _onOpenAuth;
			_onOpenAuth = null;
			finish();
			if (openAuth != null) openAuth();
		}, OnlineUiKit.ACCENT_BLUE, OnlineUiKit.ACCENT_BLUE_HOVER, FlxColor.WHITE, 14, 15, _camModal), 14);
		_guestGroup.add(goAuthBtn);

		// logged-in friends UI
		_mainGroup = new FlxGroup();
		add(_mainGroup);

		_addField = OnlineUiKit.themeInput(new MiuixInputField(_mx + 26, _my + 70, innerW - 224, 42, '', tr('online_friends_add_ph', 'Username...'), 14, _camModal));
		_addField.maxLength = 20;
		_addField.onSubmit = doAddFriend;
		_mainGroup.add(_addField);

		var addBtn = OnlineUiKit.styleMiuixPrimary(new MiuixButton(_mx + 26 + innerW - 214, _my + 70, 102, 42, tr('online_friends_add_btn', '+ Add'), doAddFriend,
			OnlineUiKit.ACCENT_BLUE, OnlineUiKit.ACCENT_BLUE_HOVER, FlxColor.WHITE, 12, 14, _camModal), 12);
		_mainGroup.add(addBtn);

		var lookupBtn = OnlineUiKit.styleMiuixSecondary(new MiuixButton(_mx + 26 + innerW - 104, _my + 70, 104, 42, tr('online_profile_btn', 'Profile'), function()
		{
			PsychUIInputText.focusOn = null;
			var u:String = _addField != null && _addField.text != null ? _addField.text.trim() : '';
			if (u.startsWith('@')) u = u.substr(1).trim();
			if (u.length < 3)
			{
				if (_noticeTxt != null)
				{
					_noticeTxt.text = tr('online_lookup_short', 'Enter a username (3+ chars).');
					_noticeTxt.color = OnlineUiKit.ACCENT_RED_TXT;
				}
				return;
			}
			FlxG.sound.play(Paths.sound('scrollMenu'), 0.6);
			persistentUpdate = false;
			openSubState(new OnlineUserProfileSubState(u, _inRoom, null, function()
			{
				if (exists && alive && !_closing) rebuildRows();
			}, function() finish()));
		}, OnlineUiKit.BTN_SECONDARY, OnlineUiKit.BTN_SECONDARY_HOVER, OnlineUiKit.BTN_SECONDARY_TXT, 12, 14, _camModal), 12);
		_mainGroup.add(lookupBtn);

		_tabSeg = OnlineUiKit.themeSegmented(new MiuixSegmented(_mx + 26, _my + 122, innerW, 38, [
			tr('online_friends_tab', 'Friends ({1})', [OnlineManager.friends.length]),
			tr('online_requests_tab', 'Requests ({1})', [OnlineManager.incomingRequests.length])
		], 0, function(idx)
		{
			_tabIndex = idx;
			_page = 0;
			rebuildRows();
		}, 12, _camModal));
		_mainGroup.add(_tabSeg);

		_rowsGroup = new FlxGroup();
		_mainGroup.add(_rowsGroup);

		_noticeTxt = MiuixUI.makeText(_mx + 26, _my + _mh - 74, innerW, '', 12, OnlineUiKit.ACCENT_CYAN, true, CENTER, _camModal);
		_mainGroup.add(_noticeTxt);

		_prevBtn = OnlineUiKit.styleMiuixSecondary(new MiuixButton(_mx + 26, _my + _mh - 48, 86, 32, '< ' + tr('online_prev_btn', 'Prev'), function()
		{
			if (_page > 0) { _page--; rebuildRows(); }
		}, OnlineUiKit.BTN_SECONDARY, OnlineUiKit.BTN_SECONDARY_HOVER, OnlineUiKit.BTN_SECONDARY_TXT, 10, 12, _camModal), 12);
		_mainGroup.add(_prevBtn);

		_pageTxt = MiuixUI.makeText(_mx + 120, _my + _mh - 40, innerW - 240, '', 12, OnlineUiKit.TXT_SECONDARY, true, CENTER, _camModal);
		_mainGroup.add(_pageTxt);

		_nextBtn = OnlineUiKit.styleMiuixSecondary(new MiuixButton(_mx + _mw - 26 - 86, _my + _mh - 48, 86, 32, tr('online_next_btn', 'Next') + ' >', function()
		{
			_page++;
			rebuildRows();
		}, OnlineUiKit.BTN_SECONDARY, OnlineUiKit.BTN_SECONDARY_HOVER, OnlineUiKit.BTN_SECONDARY_TXT, 10, 12, _camModal), 12);
		_mainGroup.add(_nextBtn);

		_prevOnFriendsUpdated = OnlineManager.onFriendsUpdated;
		_prevOnFriendNotice = OnlineManager.onFriendNotice;

		OnlineManager.onFriendsUpdated = function()
		{
			if (_prevOnFriendsUpdated != null) _prevOnFriendsUpdated();
			if (!exists || !alive || _closing) return;
			rebuildRows();
		};
		OnlineManager.onFriendNotice = function(ok:Bool, msg:String)
		{
			if (_prevOnFriendNotice != null) _prevOnFriendNotice(ok, msg);
			if (!exists || !alive || _closing) return;
			if (_noticeTxt != null)
			{
				_noticeTxt.text = msg != null ? msg : '';
				_noticeTxt.color = ok ? OnlineUiKit.ACCENT_GREEN_TXT : OnlineUiKit.ACCENT_RED_TXT;
			}
			FlxG.sound.play(Paths.sound(ok ? 'confirmMenu' : 'cancelMenu'), 0.55);
		};

		var logged:Bool = OnlineManager.isLoggedIn();
		_guestGroup.visible = !logged;
		_guestGroup.active = !logged;
		_mainGroup.visible = logged;
		_mainGroup.active = logged;
		if (logged)
		{
			OnlineManager.requestFriendsList();
			rebuildRows();
		}
	}

	function doAddFriend()
	{
		PsychUIInputText.focusOn = null;
		var u:String = _addField.text != null ? _addField.text.trim() : '';
		if (u.length < 3) return;
		OnlineManager.sendFriendRequest(u);
		_addField.text = '';
	}

	function rebuildRows()
	{
		if (_rowsGroup == null) return;
		_rowsGroup.clear();

		var innerW:Int = _mw - 52;
		var startY:Float = _my + 174;
		var rowH = 68;
		var gap = 10;

		if (_tabIndex == 0)
		{
			var list = OnlineManager.friends;
			var totalPages = Std.int(Math.max(1, Math.ceil(list.length / PER_PAGE)));
			if (_page >= totalPages) _page = totalPages - 1;
			if (_page < 0) _page = 0;

			_prevBtn.visible = totalPages > 1 && _page > 0;
			_nextBtn.visible = totalPages > 1 && _page < totalPages - 1;
			_pageTxt.text = list.length > 0 ? '${_page + 1} / $totalPages' : '';

			if (list.length == 0)
			{
				_rowsGroup.add(MiuixUI.makeText(_mx + 36, startY + 90, innerW - 20, tr('online_friends_empty', 'No friends yet. Add someone by username above!'), 14, OnlineUiKit.TXT_SECONDARY, false, CENTER, _camModal));
				return;
			}

			var startIdx:Int = _page * PER_PAGE;
			var endIdx = Std.int(Math.min(list.length, startIdx + PER_PAGE));
			for (i in startIdx...endIdx)
			{
				var f = list[i];
				var ry:Float = startY + (i - startIdx) * (rowH + gap);
				var isOnlineRow = (f.status != 'offline');
				_rowsGroup.add(OnlineUiKit.makeGlassPanel(_mx + 26, ry, innerW, rowH, 0x1EFFFFFF, 16, 0x2CFFFFFF, 1.0, false, _camModal));

				var fRingCols = [0xFF2CCE66, 0xFF3482FF, 0xFFF59E0B, 0xFF8B5CF6];
				var avX:Float = _mx + 62;
				var avY = ry + rowH * 0.5;
				var fCol:Int = fRingCols[i % fRingCols.length];
				var fPhoto = (f.avatarHash != null && f.avatarHash.length > 0)
					? online.OnlineAvatarManager.getBitmap(f.username, f.avatarHash, false)
					: null;
				var hasPhoto:Bool = (fPhoto != null);
				if (hasPhoto)
				{
					_rowsGroup.add(online.OnlineAvatarManager.makeSquirclePhotoSprite(avX, avY, 52, fPhoto, 'f_' + f.username + '_' + f.avatarHash, fCol, OnlineUiKit.BG_CARD, _camModal));
				}

				var stCol:Int = OnlineUiKit.TXT_MUTED;
				var stTxt:String = tr('online_status_offline', 'Offline');
				if (f.status == 'lobby')
				{
					stCol = OnlineUiKit.ACCENT_GREEN_TXT;
					stTxt = tr('online_status_inroom', 'In room: {1}', [f.roomName != null && f.roomName.length > 0 ? f.roomName : f.roomId]);
				}
				else if (f.status == 'online')
				{
					stCol = OnlineUiKit.ACCENT_CYAN;
					stTxt = tr('online_status_online', 'Online');
				}
				else if (f.status == 'ingame')
				{
					stCol = OnlineUiKit.ACCENT_AMBER_TXT;
					stTxt = (f.song != null && f.song.length > 0) ? tr('online_status_playing_song', 'Playing {1}', [f.song]) : tr('online_status_playing', 'In match');
				}

				var profX:Float = _mx + _mw - 26 - 230;
				var lastSeenW = 144;
				var lastSeenX:Float = profX - lastSeenW - 10;
				var textX:Float = hasPhoto ? (_mx + 94) : (_mx + 42);
				var nameW = Std.int(Math.max(116, lastSeenX - textX - 6));

				var stDotCol:Int = (f.status == 'lobby') ? 0xFF22C55E : (f.status == 'online' ? 0xFF38BDF8 : (f.status == 'ingame' ? 0xFFF59E0B : 0xFF475569));
				_rowsGroup.add(OnlineUiKit.makeDot(textX, ry + 40, 8, stDotCol, _camModal));
				_rowsGroup.add(MiuixUI.makeText(textX, ry + 13, nameW, f.username, 16, OnlineUiKit.TXT_PRIMARY, true, LEFT, _camModal));
				_rowsGroup.add(MiuixUI.makeText(textX + 13, ry + 36, nameW - 13, stTxt, 12, stCol, false, LEFT, _camModal));

				var lastSeenStr:String = formatLastSeen(f);
				if (lastSeenStr.length > 0)
				{
					var lastSeenCol:Int = (f.status != 'offline') ? OnlineUiKit.ACCENT_CYAN : OnlineUiKit.TXT_MUTED;
					_rowsGroup.add(MiuixUI.makeText(lastSeenX, ry + 26, lastSeenW, lastSeenStr, 11, lastSeenCol, false, RIGHT, _camModal));
				}

				var fname:String = f.username;
				var fEntry = f;
				var profBtn = OnlineUiKit.styleMiuixSecondary(new MiuixButton(profX, ry + 15, 82, 38, tr('online_profile_btn', 'Profile'), function()
				{
					FlxG.sound.play(Paths.sound('scrollMenu'), 0.6);
					persistentUpdate = false;
					openSubState(new OnlineUserProfileSubState(fname, _inRoom, fEntry, function()
					{
						if (exists && alive && !_closing) rebuildRows();
					}, function() finish()));
				}, OnlineUiKit.BTN_SECONDARY, OnlineUiKit.BTN_SECONDARY_HOVER, OnlineUiKit.BTN_SECONDARY_TXT, 12, 12, _camModal), 12);
				_rowsGroup.add(profBtn);
				if (_inRoom && f.status != 'offline')
				{
					var invBtn:MiuixButton = null;
					invBtn = OnlineUiKit.styleMiuixPrimary(new MiuixButton(_mx + _mw - 26 - 142, ry + 15, 96, 38, tr('online_invite_btn', 'Invite'), function()
					{
						OnlineManager.inviteFriendToRoom(fname);
						if (invBtn != null)
						{
							invBtn.setText(tr('online_invite_sent_short', 'Sent!'));
							OnlineUiKit.styleMiuixSuccess(invBtn, 12);
						}
					}, OnlineUiKit.ACCENT_BLUE, OnlineUiKit.ACCENT_BLUE_HOVER, FlxColor.WHITE, 12, 12, _camModal), 12);
					_rowsGroup.add(invBtn);
				}
				else if (!_inRoom && f.status == 'lobby' && f.roomId != null && f.roomId.length > 0)
				{
					var rid:String = f.roomId;
					var rTitle:String = (f.roomName != null && f.roomName.length > 0) ? f.roomName : rid;
					var needsPass = (f.hasPassword == true);
					var joinBtn = OnlineUiKit.styleMiuixSuccess(new MiuixButton(_mx + _mw - 26 - 142, ry + 15, 96, 38, tr('online_join_btn', 'Join'), function()
					{
						FlxG.sound.play(Paths.sound('confirmMenu'), 0.6);
						if (needsPass)
						{
							persistentUpdate = false;
							openSubState(new OnlineRoomPasswordSubState(rTitle, '', function(pass:String)
							{
								finish();
								OnlineManager.joinRoom(rid, pass);
							}));
						}
						else
						{
							finish();
							OnlineManager.joinRoom(rid, '');
						}
					}, OnlineUiKit.ACCENT_GREEN, OnlineUiKit.ACCENT_GREEN_HOVER, FlxColor.WHITE, 11, 12, _camModal), 12);
					_rowsGroup.add(joinBtn);
				}

				var rmBtn = OnlineUiKit.styleMiuixDangerSoft(new MiuixButton(_mx + _mw - 26 - 38, ry + 15, 34, 38, 'X', function()
				{
					OnlineManager.removeFriend(fname);
				}, OnlineUiKit.ACCENT_RED_BG, OnlineUiKit.ACCENT_RED, OnlineUiKit.ACCENT_RED_TXT, 11, 12, _camModal), 12);
				_rowsGroup.add(rmBtn);
			}
		}
		else
		{
			var reqs = OnlineManager.incomingRequests;
			var totalPages = Std.int(Math.max(1, Math.ceil(reqs.length / PER_PAGE)));
			if (_page >= totalPages) _page = totalPages - 1;
			if (_page < 0) _page = 0;

			_prevBtn.visible = totalPages > 1 && _page > 0;
			_nextBtn.visible = totalPages > 1 && _page < totalPages - 1;
			_pageTxt.text = reqs.length > 0 ? '${_page + 1} / $totalPages' : '';

			if (reqs.length == 0)
			{
				_rowsGroup.add(MiuixUI.makeText(_mx + 36, startY + 90, innerW - 20, tr('online_requests_empty', 'No pending friend requests.'), 14, OnlineUiKit.TXT_SECONDARY, false, CENTER, _camModal));
				return;
			}

			var startIdx:Int = _page * PER_PAGE;
			var endIdx = Std.int(Math.min(reqs.length, startIdx + PER_PAGE));
			for (i in startIdx...endIdx)
			{
				var r = reqs[i];
				var ry:Float = startY + (i - startIdx) * (rowH + gap);
				_rowsGroup.add(OnlineUiKit.makeGlassPanel(_mx + 26, ry, innerW, rowH, 0x1EFFFFFF, 16, 0x2CFFFFFF, 1.0, false, _camModal));

				_rowsGroup.add(MiuixUI.makeText(_mx + 42, ry + 14, innerW - 320, r.username, 16, OnlineUiKit.TXT_PRIMARY, true, LEFT, _camModal));
				_rowsGroup.add(MiuixUI.makeText(_mx + 42, ry + 36, innerW - 320, tr('online_request_wants_friend', 'Wants to be your friend'), 12, OnlineUiKit.TXT_SECONDARY, false, LEFT, _camModal));

				var rname:String = r.username;
				var rProfBtn = OnlineUiKit.styleMiuixSecondary(new MiuixButton(_mx + _mw - 26 - 284, ry + 15, 80, 38, tr('online_profile_btn', 'Profile'), function()
				{
					FlxG.sound.play(Paths.sound('scrollMenu'), 0.6);
					persistentUpdate = false;
					openSubState(new OnlineUserProfileSubState(rname, _inRoom, null, function()
					{
						if (exists && alive && !_closing) rebuildRows();
					}, function() finish()));
				}, OnlineUiKit.BTN_SECONDARY, OnlineUiKit.BTN_SECONDARY_HOVER, OnlineUiKit.BTN_SECONDARY_TXT, 10, 12, _camModal), 12);
				_rowsGroup.add(rProfBtn);

				var accBtn = OnlineUiKit.styleMiuixSuccess(new MiuixButton(_mx + _mw - 26 - 196, ry + 15, 92, 38, tr('online_accept_btn', 'Accept'), function()
				{
					OnlineManager.acceptFriendRequest(rname);
				}, OnlineUiKit.ACCENT_GREEN, OnlineUiKit.ACCENT_GREEN_HOVER, FlxColor.WHITE, 11, 12, _camModal), 12);
				_rowsGroup.add(accBtn);

				var decBtn = OnlineUiKit.styleMiuixDangerSoft(new MiuixButton(_mx + _mw - 26 - 96, ry + 15, 92, 38, tr('online_decline_btn', 'Decline'), function()
				{
					OnlineManager.declineFriendRequest(rname);
				}, OnlineUiKit.ACCENT_RED_BG, OnlineUiKit.ACCENT_RED, OnlineUiKit.ACCENT_RED_TXT, 11, 12, _camModal), 12);
				_rowsGroup.add(decBtn);
			}
		}
	}

	function finish()
	{
		if (_closing) return;
		_closing = true;
		PsychUIInputText.focusOn = null;
		OnlineManager.onFriendsUpdated = _prevOnFriendsUpdated;
		OnlineManager.onFriendNotice = _prevOnFriendNotice;
		#if mobile
		if (touchPad != null)
			touchPad.deactivate();
		#end
		var cb = _onClosed;
		_onClosed = null;
		Controls.suppressBack(0.2);
		close();
		if (cb != null) cb();
	}

	override function closeSubState()
	{
		persistentUpdate = true;
		super.closeSubState();
	}

	override function update(elapsed:Float)
	{
		#if mobile
		if (touchPad != null && touchPad.visible)
		{
			touchPad.visible = false;
			touchPad.active = false;
		}
		#end
		if (subState != null)
		{
			super.update(elapsed);
			return;
		}
		super.update(elapsed);
		if (_closing) return;
		OnlineManager.poll();
		if (_lastAvatarVer != online.OnlineAvatarManager.version)
		{
			_lastAvatarVer = online.OnlineAvatarManager.version;
			rebuildRows();
		}

		var typing:Bool = (PsychUIInputText.focusOn != null);
		if (!typing && (controls.BACK #if android || FlxG.android.justReleased.BACK #end))
		{
			FlxG.sound.play(Paths.sound('cancelMenu'), 0.6);
			finish();
		}
	}

	override function destroy()
	{
		OnlineManager.onFriendsUpdated = _prevOnFriendsUpdated;
		OnlineManager.onFriendNotice = _prevOnFriendNotice;
		super.destroy();
		if (_camModal != null)
		{
			try { FlxG.cameras.remove(_camModal, true); } catch (_:Dynamic) {}
			_camModal = null;
		}
	}
}
