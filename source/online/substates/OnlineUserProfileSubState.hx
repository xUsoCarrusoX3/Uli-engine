package online.substates;

import backend.Language;
import backend.MusicBeatSubstate;
import backend.ui.MiuixUI;
import backend.ui.MiuixUI.MiuixButton;
import flixel.FlxCamera;
import flixel.FlxG;
import flixel.FlxSprite;
import flixel.group.FlxGroup;
import flixel.text.FlxText;
import flixel.util.FlxColor;
import online.OnlineManager;
import online.OnlineManager.OnlineFriendEntry;
import online.OnlineManager.OnlineUserProfile;
import online.OnlineUiKit;

using StringTools;

class OnlineUserProfileSubState extends MusicBeatSubstate
{
	var _username:String;
	var _inRoom:Bool;
	var _fallbackFriend:OnlineFriendEntry;
	var _onClosed:Void->Void;
	var _onJoinedRoom:Void->Void;

	var _camModal:FlxCamera;
	var _contentGroup:FlxGroup;
	var _closing:Bool = false;

	var _nameTxt:FlxText;
	var _statusTxt:FlxText;
	var _bioTxt:FlxText;
	var _statsTxt:FlxText;
	var _noticeTxt:FlxText;
	var _avatarGroup:FlxGroup;
	var _actionGroup:FlxGroup;
	var _curProfile:OnlineUserProfile = null;
	var _avCenterX:Float = 0;
	var _avCenterY:Float = 0;
	var _lastAvatarVer:Int = -1;

	var _prevOnProfile:Bool->OnlineUserProfile->String->Void = null;
	var _prevOnFriendNotice:Bool->String->Void = null;
	var _prevOnAvatarResult:Bool->String->String->Void = null;
	var _mx:Float = 0;
	var _my:Float = 0;
	var _mw:Int = 540;
	var _mh:Int = 448;

	inline static function tr(key:String, def:String, ?vals:Array<Dynamic>):String
		return Language.getPhrase(key, def, vals);

	public function new(username:String, inRoom:Bool = false, ?fallbackFriend:OnlineFriendEntry = null, ?onClosed:Void->Void, ?onJoinedRoom:Void->Void)
	{
		super();
		_username = username != null ? username.trim() : '';
		if (_username.startsWith('@')) _username = _username.substr(1).trim();
		_inRoom = inRoom;
		_fallbackFriend = fallbackFriend;
		_onClosed = onClosed;
		_onJoinedRoom = onJoinedRoom;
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
		backdrop.alpha = OnlineUiKit.isDarkMode ? 0.50 : 0.34;
		backdrop.scrollFactor.set();
		backdrop.cameras = [_camModal];
		add(backdrop);

		_mw = Std.int(Math.min(540, FlxG.width - 60));
		_mh = 460;
		_mx = (FlxG.width - _mw) * 0.5;
		_my = (FlxG.height - _mh) * 0.5;
		var innerW:Int = _mw - 56;

		add(OnlineUiKit.makeGlassPanel(_mx, _my, _mw, _mh, 0xD8121622, 24, 0x4EFFFFFF, 1.15, false, _camModal));
		add(OnlineUiKit.makeDivider(_mx + 28, _my + 60, innerW, 0x26FFFFFF, _camModal));
		add(MiuixUI.makeText(_mx + 28, _my + 18, innerW - 56, tr('online_profile_title', 'Player Profile'), 21, OnlineUiKit.TXT_PRIMARY, true, LEFT, _camModal));

		var closeBtn = OnlineUiKit.styleMiuixSecondary(new MiuixButton(_mx + _mw - 64, _my + 13, 36, 36, 'X', function() finish(),
			0x28FFFFFF, 0x3EFFFFFF, FlxColor.WHITE, 12, 14, _camModal), 12);
		add(closeBtn);

		_contentGroup = new FlxGroup();
		add(_contentGroup);

		// profile header blends with the dialog background (no extra backing box)
		_avCenterX = _mx + 74;
		_avCenterY = _my + 122;
		_avatarGroup = new FlxGroup();
		_contentGroup.add(_avatarGroup);

		_nameTxt = MiuixUI.makeText(_mx + 28, _my + 92, innerW, '@' + _username, 22, OnlineUiKit.TXT_PRIMARY, true, LEFT, _camModal);
		_contentGroup.add(_nameTxt);
		_statusTxt = MiuixUI.makeText(_mx + 28, _my + 124, innerW, tr('online_loading', 'Loading profile...'), 12, OnlineUiKit.ACCENT_BLUE_TXT, false, LEFT, _camModal);
		_contentGroup.add(_statusTxt);
		rebuildProfileAvatar(_username, _fallbackFriend != null ? _fallbackFriend.skin : '', _fallbackFriend != null ? _fallbackFriend.avatarHash : '', '');

		// stats bar
		_contentGroup.add(OnlineUiKit.makeGlassPanel(_mx + 28, _my + 180, innerW, 42, 0x1EFFFFFF, 16, 0x2CFFFFFF, 1.0, false, _camModal));
		_statsTxt = MiuixUI.makeText(_mx + 40, _my + 191, innerW - 24, '', 13, OnlineUiKit.TXT_PRIMARY, true, CENTER, _camModal);
		_contentGroup.add(_statsTxt);

		// bio / description panel
		_contentGroup.add(MiuixUI.makeText(_mx + 28, _my + 234, innerW, tr('online_profile_bio_lbl', 'DESCRIPTION'), 11, OnlineUiKit.TXT_MUTED, true, LEFT, _camModal));
		_contentGroup.add(OnlineUiKit.makeGlassPanel(_mx + 28, _my + 254, innerW, 82, 0x1EFFFFFF, 16, 0x2CFFFFFF, 1.0, false, _camModal));
		_bioTxt = MiuixUI.makeText(_mx + 42, _my + 266, innerW - 28, '...', 13, OnlineUiKit.TXT_SECONDARY, false, LEFT, _camModal);
		_contentGroup.add(_bioTxt);

		_noticeTxt = MiuixUI.makeText(_mx + 28, _my + 344, innerW, '', 12, OnlineUiKit.ACCENT_AMBER_TXT, true, CENTER, _camModal);
		_contentGroup.add(_noticeTxt);

		_actionGroup = new FlxGroup();
		_contentGroup.add(_actionGroup);

		if (_fallbackFriend != null)
		{
			applyProfile({
				username: _fallbackFriend.username,
				skin: _fallbackFriend.skin,
				bio: _fallbackFriend.bio != null ? _fallbackFriend.bio : '',
				avatarHash: _fallbackFriend.avatarHash != null ? _fallbackFriend.avatarHash : '',
				createdAt: 0,
				wins: _fallbackFriend.wins,
				matches: _fallbackFriend.matches,
				status: _fallbackFriend.status,
				roomId: _fallbackFriend.roomId,
				roomName: _fallbackFriend.roomName,
				hasPassword: _fallbackFriend.hasPassword,
				song: _fallbackFriend.song,
				isFriend: true,
				hasPendingIn: false,
				hasPendingOut: false
			});
		}

		_prevOnProfile = OnlineManager.onUserProfileLoaded;
		_prevOnFriendNotice = OnlineManager.onFriendNotice;
		_prevOnAvatarResult = OnlineManager.onAvatarResult;
		OnlineManager.onAvatarResult = function(ok:Bool, status:String, msg:String)
		{
			if (_prevOnAvatarResult != null) _prevOnAvatarResult(ok, status, msg);
			if (!exists || !alive || _closing) return;
			if (_noticeTxt != null)
			{
				_noticeTxt.text = msg != null ? msg : '';
				_noticeTxt.color = ok ? (status == 'pending' ? OnlineUiKit.ACCENT_AMBER_TXT : OnlineUiKit.ACCENT_GREEN_TXT) : OnlineUiKit.ACCENT_RED_TXT;
			}
			OnlineManager.requestUserProfile(_username);
		};
		OnlineManager.onUserProfileLoaded = function(ok:Bool, prof:OnlineUserProfile, err:String)
		{
			if (!exists || !alive || _closing) return;
			if (!ok || prof == null)
			{
				if (_statusTxt != null)
				{
					_statusTxt.text = err.length > 0 ? err : 'Could not load profile.';
					_statusTxt.color = OnlineUiKit.ACCENT_RED_TXT;
				}
				return;
			}
			applyProfile(prof);
		};
		OnlineManager.onFriendNotice = function(ok:Bool, msg:String)
		{
			if (_prevOnFriendNotice != null) _prevOnFriendNotice(ok, msg);
			if (!exists || !alive || _closing) return;
			if (_noticeTxt != null)
			{
				_noticeTxt.text = msg;
				_noticeTxt.color = ok ? OnlineUiKit.ACCENT_GREEN_TXT : OnlineUiKit.ACCENT_RED_TXT;
			}
			OnlineManager.requestUserProfile(_username);
		};

		OnlineManager.requestUserProfile(_username);
	}

	function rebuildProfileAvatar(username:String, skin:String, avatarHash:String, pendingHash:String)
	{
		if (_avatarGroup == null) return;
		for (m in _avatarGroup.members)
			if (m != null) m.destroy();
		_avatarGroup.clear();
		_lastAvatarVer = online.OnlineAvatarManager.version;

		var isSelf:Bool = (OnlineManager.account != null && OnlineManager.account.username != null
			&& username != null && OnlineManager.account.username.toLowerCase() == username.toLowerCase());
		var appH:String = avatarHash != null ? avatarHash.trim() : '';
		var pendH:String = (isSelf && pendingHash != null) ? pendingHash.trim() : '';
		var borderCol:Int = (pendH.length > 0) ? 0xFFF59E0B : OnlineUiKit.ACCENT_CYAN;

		var photoBmp:openfl.display.BitmapData = isSelf ? online.OnlineAvatarManager.getLocalPreview(username) : null;
		var cacheTag = 'local_' + username + '_' + _lastAvatarVer;
		if (photoBmp == null && pendH.length > 0)
		{
			photoBmp = online.OnlineAvatarManager.getBitmap(username, pendH, true);
			cacheTag = 'p_' + username + '_' + pendH;
		}
		if (photoBmp == null && appH.length > 0)
		{
			photoBmp = online.OnlineAvatarManager.getBitmap(username, appH, false);
			cacheTag = 'a_' + username + '_' + appH;
			borderCol = OnlineUiKit.ACCENT_CYAN;
		}

		var innerW:Int = _mw - 56;
		if (photoBmp != null)
		{
			_avatarGroup.add(online.OnlineAvatarManager.makeSquirclePhotoSprite(_avCenterX, _avCenterY, 72, photoBmp, cacheTag, borderCol, OnlineUiKit.BG_CARD, _camModal));
			if (_nameTxt != null) { _nameTxt.x = _mx + 120; _nameTxt.fieldWidth = innerW - 104; }
			if (_statusTxt != null) { _statusTxt.x = _mx + 120; _statusTxt.fieldWidth = innerW - 104; }
			return;
		}

		// no profile photo: omit default character icon and align profile text flush-left
		if (_nameTxt != null) { _nameTxt.x = _mx + 28; _nameTxt.fieldWidth = innerW; }
		if (_statusTxt != null) { _statusTxt.x = _mx + 28; _statusTxt.fieldWidth = innerW; }
	}

	function applyProfile(p:OnlineUserProfile)
	{
		if (p == null) return;
		_curProfile = p;
		rebuildProfileAvatar(p.username, p.skin, p.avatarHash, p.avatarPendingHash);
		var st = p.status != null ? p.status : 'offline';
		var stCol:Int = OnlineUiKit.TXT_MUTED;
		var stStr:String = tr('online_status_offline', 'Offline');
		if (st == 'lobby')
		{
			stCol = OnlineUiKit.ACCENT_GREEN_TXT;
			stStr = tr('online_status_inroom', 'In room: {1}', [p.roomName != null && p.roomName.length > 0 ? p.roomName : p.roomId]);
		}
		else if (st == 'online')
		{
			stCol = OnlineUiKit.ACCENT_CYAN;
			stStr = tr('online_status_online', 'Online');
		}
		else if (st == 'ingame')
		{
			stCol = OnlineUiKit.ACCENT_AMBER_TXT;
			stStr = (p.song != null && p.song.length > 0) ? tr('online_status_playing_song', 'Playing {1}', [p.song]) : tr('online_status_playing', 'In match');
		}
		if (_statusTxt != null)
		{
			_statusTxt.text = stStr;
			_statusTxt.color = stCol;
		}
		var wr:Int = p.matches > 0 ? Math.round((p.wins / p.matches) * 100) : 0;
		if (_statsTxt != null)
			_statsTxt.text = tr('online_profile_stats_full', '{1} Wins   •   {2} Matches   •   {3}% Win Rate', [p.wins, p.matches, wr]);
		if (_bioTxt != null)
		{
			var b:String = p.bio != null ? p.bio.trim() : '';
			_bioTxt.text = b.length > 0 ? b : tr('online_profile_no_bio', 'No description written yet.');
			_bioTxt.color = b.length > 0 ? OnlineUiKit.TXT_PRIMARY : OnlineUiKit.TXT_MUTED;
		}

		if (_actionGroup == null) return;
		for (m in _actionGroup.members)
		{
			if (m != null) m.destroy();
		}
		_actionGroup.clear();

		var innerW:Int = _mw - 56;
		var btnY:Float = _my + _mh - 92;
		var row2Y:Float = _my + _mh - 46;
		var btns:Array<{label:String, col1:Int, col2:Int, col3:Int, cb:Void->Void}> = [];

		var isSelf:Bool = (OnlineManager.account != null && OnlineManager.account.username != null
			&& OnlineManager.account.username.toLowerCase() == p.username.toLowerCase());

		if (isSelf)
		{
			if (_noticeTxt != null && p.avatarPendingHash != null && p.avatarPendingHash.length > 0)
			{
				_noticeTxt.text = tr('online_avatar_pending', 'Your new photo is waiting for admin approval.');
				_noticeTxt.color = OnlineUiKit.ACCENT_AMBER_TXT;
			}
			else if (_noticeTxt != null && p.avatarRejectReason != null && p.avatarRejectReason.length > 0 && (_noticeTxt.text == null || _noticeTxt.text.length == 0))
			{
				_noticeTxt.text = tr('online_avatar_rejected', 'Photo rejected: {1}', [p.avatarRejectReason]);
				_noticeTxt.color = OnlineUiKit.ACCENT_RED_TXT;
			}
			btns.push({
				label: tr('online_change_photo_btn', 'Change Photo'),
				col1: 0xFF289CE0, col2: 0xFF3FB8FF, col3: 0xFF135280,
				cb: function()
				{
					FlxG.sound.play(Paths.sound('scrollMenu'), 0.55);
					online.OnlineAvatarManager.pickAndUploadAvatar(function(ok:Bool, msg:String)
					{
						if (!exists || !alive || _closing) return;
						if (_noticeTxt != null)
						{
							_noticeTxt.text = msg != null ? msg : '';
							_noticeTxt.color = ok ? OnlineUiKit.ACCENT_CYAN : OnlineUiKit.ACCENT_RED_TXT;
						}
						if (_curProfile != null)
							rebuildProfileAvatar(_curProfile.username, _curProfile.skin, _curProfile.avatarHash, _curProfile.avatarPendingHash);
					});
				}
			});
			var hasSelfPhoto:Bool = ((p.avatarHash != null && p.avatarHash.length > 0) || (p.avatarPendingHash != null && p.avatarPendingHash.length > 0));
			if (hasSelfPhoto)
			{
				btns.push({
					label: tr('online_remove_photo_btn', 'Remove Photo'),
					col1: 0xFF8C2636, col2: 0xFFB03448, col3: 0xFF4E141E,
					cb: function()
					{
						FlxG.sound.play(Paths.sound('cancelMenu'), 0.5);
						online.OnlineAvatarManager.clearLocalPreview();
						OnlineManager.removeAvatar();
					}
				});
			}
		}

		if (_inRoom && (st == 'online' || (st == 'lobby' && OnlineManager.room != null && p.roomId != OnlineManager.room.id)))
		{
			btns.push({
				label: tr('online_invite_btn', 'Invite to Room'),
				col1: 0xFF289CE0, col2: 0xFF3FB8FF, col3: 0xFF135280,
				cb: function()
				{
					FlxG.sound.play(Paths.sound('confirmMenu'), 0.6);
					OnlineManager.inviteFriendToRoom(p.username);
				}
			});
		}
		else if (!_inRoom && st == 'lobby' && p.roomId != null && p.roomId.length > 0)
		{
			var rid = p.roomId;
			var rTitle = (p.roomName != null && p.roomName.length > 0) ? p.roomName : rid;
			var needsPass = (p.hasPassword == true);
			btns.push({
				label: tr('online_join_btn', 'Join Room'),
				col1: 0xFF2CCE66, col2: 0xFF3FE07A, col3: 0xFF18823E,
				cb: function()
				{
					FlxG.sound.play(Paths.sound('confirmMenu'), 0.6);
					if (needsPass)
					{
						persistentUpdate = false;
						openSubState(new OnlineRoomPasswordSubState(rTitle, '', function(pass:String)
						{
							var cb = _onJoinedRoom;
							finish();
							OnlineManager.joinRoom(rid, pass);
							if (cb != null) cb();
						}));
					}
					else
					{
						var cb = _onJoinedRoom;
						finish();
						OnlineManager.joinRoom(rid, '');
						if (cb != null) cb();
					}
				}
			});
		}

		if (!isSelf && p.isFriend != true && p.hasPendingOut != true)
		{
			btns.push({
				label: p.hasPendingIn == true ? tr('online_accept_btn', 'Accept Friend') : tr('online_add_friend_btn', 'Add Friend'),
				col1: 0xFF2CCE66, col2: 0xFF3FE07A, col3: 0xFF18823E,
				cb: function()
				{
					FlxG.sound.play(Paths.sound('confirmMenu'), 0.55);
					if (p.hasPendingIn == true) OnlineManager.acceptFriendRequest(p.username);
					else OnlineManager.sendFriendRequest(p.username);
				}
			});
		}

		if (!isSelf)
		{
			btns.push({
				label: tr('online_report_user_btn', 'Report User'),
				col1: 0x34DC2626, col2: 0x52DC2626, col3: 0x72F87171,
				cb: function()
				{
					FlxG.sound.play(Paths.sound('scrollMenu'), 0.5);
					persistentUpdate = false;
					openSubState(new OnlineReportSubState('user', '@' + p.username));
				}
			});
		}

		if (btns.length > 0)
		{
			var gap = 10;
			var bw = Std.int((innerW - (btns.length - 1) * gap) / btns.length);
			for (i in 0...btns.length)
			{
				var info = btns[i];
				var isSoftRed = (info.col1 == 0x34DC2626);
				var b = isSoftRed
					? OnlineUiKit.styleMiuixDangerSoft(
						new MiuixButton(_mx + 28 + i * (bw + gap), btnY, bw, 38, info.label, info.cb, info.col1, info.col2, OnlineUiKit.ACCENT_RED_TXT, 14, 12, _camModal),
						14)
					: OnlineUiKit.styleModernButton(
						new MiuixButton(_mx + 28 + i * (bw + gap), btnY, bw, 38, info.label, info.cb, info.col1, info.col2, 0xFFFFFFFF, 14, 12, _camModal),
						info.col1, info.col2, 0x4EFFFFFF, 0xFFFFFFFF, 14);
				_actionGroup.add(b);
			}
		}

		var closeBottom = OnlineUiKit.styleMiuixSecondary(
			new MiuixButton(_mx + 28, row2Y, innerW, 38, tr('online_close_btn', 'Close'), function() finish(), 0x28FFFFFF, 0x3EFFFFFF, FlxColor.WHITE, 14, 12, _camModal),
			14);
		_actionGroup.add(closeBottom);
	}

	function finish()
	{
		if (_closing) return;
		_closing = true;
		OnlineManager.onUserProfileLoaded = _prevOnProfile;
		OnlineManager.onFriendNotice = _prevOnFriendNotice;
		OnlineManager.onAvatarResult = _prevOnAvatarResult;
		var cb = _onClosed;
		close();
		if (cb != null) cb();
	}

	override function destroy()
	{
		OnlineManager.onUserProfileLoaded = _prevOnProfile;
		OnlineManager.onFriendNotice = _prevOnFriendNotice;
		OnlineManager.onAvatarResult = _prevOnAvatarResult;
		if (_camModal != null)
		{
			FlxG.cameras.remove(_camModal, true);
			_camModal = null;
		}
		super.destroy();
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
			if (persistentUpdate) super.update(elapsed);
			return;
		}
		super.update(elapsed);
		OnlineManager.poll();
		if (_curProfile != null && _lastAvatarVer != online.OnlineAvatarManager.version)
			rebuildProfileAvatar(_curProfile.username, _curProfile.skin, _curProfile.avatarHash, _curProfile.avatarPendingHash);
		if (FlxG.keys.justPressed.ESCAPE #if android || FlxG.android.justReleased.BACK #end)
		{
			FlxG.sound.play(Paths.sound('cancelMenu'), 0.5);
			finish();
		}
	}
}
