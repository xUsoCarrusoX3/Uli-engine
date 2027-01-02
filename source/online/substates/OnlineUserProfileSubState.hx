package online.substates;

import backend.ClientPrefs;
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
	var _badgeGroup:FlxGroup;
	var _statusTxt:FlxText;
	var _metaTxt:FlxText;
	var _bioTxt:FlxText;
	var _rankValTxt:FlxText;
	var _fpValTxt:FlxText;
	var _accValTxt:FlxText;
	var _joinedValTxt:FlxText;
	var _footerStatsTxt:FlxText;
	var _noticeTxt:FlxText;
	var _avatarGroup:FlxGroup;
	var _actionGroup:FlxGroup;
	var _curProfile:OnlineUserProfile = null;
	var _avCenterX:Float = 0;
	var _avCenterY:Float = 0;
	var _hasAvatarPhoto:Bool = false;
	var _lastAvatarVer:Int = -1;

	var _prevOnProfile:Bool->OnlineUserProfile->String->Void = null;
	var _prevOnFriendNotice:Bool->String->Void = null;
	var _prevOnAvatarResult:Bool->String->String->Void = null;
	var _mx:Float = 0;
	var _my:Float = 0;
	var _mw:Int = 590;
	var _mh:Int = 508;

	inline static function tr(key:String, def:String, ?vals:Array<Dynamic>):String
		return Language.getPhrase(key, def, vals);

	inline static function isEs():Bool
	{
		var l:String = (ClientPrefs.data != null && ClientPrefs.data.language != null) ? ClientPrefs.data.language.toLowerCase() : '';
		return l.startsWith('es');
	}

	static function formatLastSeen(agoSec:Int, es:Bool):String
	{
		if (agoSec < 60) return es ? 'Última conexión: ahora mismo' : 'Last online: just now';
		if (agoSec < 3600)
		{
			var mins = Std.int(Math.floor(agoSec / 60));
			return es ? 'Última conexión: hace ${mins} min' : 'Last online: ${mins}m ago';
		}
		if (agoSec < 86400)
		{
			var hrs = Std.int(Math.floor(agoSec / 3600));
			return es ? 'Última conexión: hace ${hrs} h' : 'Last online: ${hrs}h ago';
		}
		var days = Std.int(Math.floor(agoSec / 86400));
		return es ? 'Última conexión: hace ${days} d' : 'Last online: ${days}d ago';
	}

	static function formatJoinedDate(ms:Null<Float>):String
	{
		if (ms == null || ms <= 0) return '—';
		try
		{
			var dt = Date.fromTime(ms);
			var dd = StringTools.lpad(Std.string(dt.getDate()), '0', 2);
			var mm = StringTools.lpad(Std.string(dt.getMonth() + 1), '0', 2);
			var yy = StringTools.lpad(Std.string(dt.getFullYear() % 100), '0', 2);
			return '$dd/$mm/$yy';
		}
		catch (_:Dynamic)
		{
			return '—';
		}
	}

	static function formatSkinLabel(raw:String):String
	{
		if (raw == null || raw.trim().length == 0) return 'Default';
		var s = raw.trim();
		var sep = s.indexOf('::');
		if (sep >= 0 && sep + 2 < s.length) s = s.substr(sep + 2);
		var slash = s.lastIndexOf('/');
		if (slash >= 0 && slash + 1 < s.length) s = s.substr(slash + 1);
		if (s.length > 22) s = s.substr(0, 20) + '..';
		return s;
	}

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

		var es:Bool = isEs();
		_camModal = new FlxCamera();
		_camModal.bgColor.alpha = 0;
		FlxG.cameras.add(_camModal, false);

		var backdrop = new FlxSprite().makeGraphic(1, 1, FlxColor.BLACK);
		backdrop.scale.set(FlxG.width, FlxG.height);
		backdrop.updateHitbox();
		backdrop.alpha = OnlineUiKit.isDarkMode ? 0.62 : 0.36;
		backdrop.scrollFactor.set();
		backdrop.cameras = [_camModal];
		add(backdrop);

		_mw = Std.int(Math.min(590, FlxG.width - 48));
		_mh = Std.int(Math.min(508, FlxG.height - 40));
		_mx = Math.floor((FlxG.width - _mw) * 0.5);
		_my = Math.floor((FlxG.height - _mh) * 0.5);
		var innerW:Int = _mw - 56;
		var dark:Bool = OnlineUiKit.isDarkMode;

		// Outer frosted Miuix glass dialog
		add(OnlineUiKit.makeGlassPanel(_mx, _my, _mw, _mh, dark ? 0xEB121622 : 0xF2FFFFFF, 24, dark ? 0x4EFFFFFF : 0x260F172A, 1.25, false, _camModal));

		// Circular close button (top-right)
		var closeBtn = OnlineUiKit.styleMiuixSecondary(
			new MiuixButton(_mx + _mw - 56, _my + 20, 34, 34, '×', function() finish(),
				dark ? 0x1EFFFFFF : 0x120F172A, dark ? 0x36FFFFFF : 0x220F172A, OnlineUiKit.TXT_SECONDARY, 17, 16, _camModal),
			17);
		add(closeBtn);

		_contentGroup = new FlxGroup();
		add(_contentGroup);

		// Header: 88x88 squircle avatar + @username + optional [ADMIN] badge + status + skin meta
		var avSize = 88;
		_avCenterX = _mx + 28 + avSize * 0.5;
		_avCenterY = _my + 26 + avSize * 0.5;
		_avatarGroup = new FlxGroup();
		_contentGroup.add(_avatarGroup);

		_nameTxt = new FlxText(_mx + 28, _my + 36, innerW - 60, '@' + _username, 26);
		_nameTxt.setFormat(Paths.font('loadScreenBold.ttf'), 26, OnlineUiKit.TXT_PRIMARY, LEFT);
		_nameTxt.antialiasing = true;
		_nameTxt.wordWrap = false;
		_nameTxt.scrollFactor.set();
		_nameTxt.cameras = [_camModal];
		_contentGroup.add(_nameTxt);

		_badgeGroup = new FlxGroup();
		_contentGroup.add(_badgeGroup);

		_statusTxt = MiuixUI.makeText(_mx + 28, _my + 75, innerW - 66, tr('online_loading', 'Loading profile...'), 13, OnlineUiKit.ACCENT_BLUE_TXT, false, LEFT, _camModal);
		_contentGroup.add(_statusTxt);

		_metaTxt = MiuixUI.makeText(_mx + 28, _my + 96, innerW - 80, '', 12, OnlineUiKit.TXT_MUTED, false, LEFT, _camModal);
		_contentGroup.add(_metaTxt);

		rebuildProfileAvatar(_username, _fallbackFriend != null ? _fallbackFriend.skin : '', _fallbackFriend != null ? _fallbackFriend.avatarHash : '', '', '', false, null);

		// Bio / Description inset card
		var bioLblY:Float = _my + 132;
		var bioLbl = MiuixUI.makeText(_mx + 28, bioLblY, innerW, es ? 'BIOGRAFÍA' : 'BIO', 11, OnlineUiKit.TXT_MUTED, true, LEFT, _camModal);
		_contentGroup.add(bioLbl);

		var bioY:Float = bioLblY + 18;
		var bioH = 54;
		var insetFill:Int = dark ? 0x16FFFFFF : 0x0C0F172A;
		var insetRim:Int = dark ? 0x2CFFFFFF : 0x1E0F172A;
		_contentGroup.add(OnlineUiKit.makeGlassPanel(_mx + 28, bioY, innerW, bioH, insetFill, 15, insetRim, 1.0, false, _camModal));
		_bioTxt = MiuixUI.makeText(_mx + 44, bioY + 16, innerW - 32, '...', 13, OnlineUiKit.TXT_SECONDARY, false, LEFT, _camModal);
		_contentGroup.add(_bioTxt);

		// Statistics divider header
		var divY:Float = bioY + bioH + 20;
		var secTitle = es ? 'ESTADÍSTICAS' : 'STATISTICS';
		var secTxt = new FlxText(_mx + 28, divY, 0, secTitle, 11);
		secTxt.setFormat(Paths.font('loadScreenBold.ttf'), 11, OnlineUiKit.TXT_MUTED, LEFT);
		secTxt.antialiasing = true;
		secTxt.scrollFactor.set();
		secTxt.cameras = [_camModal];
		secTxt.autoSize = true;
		secTxt.drawFrame(true);
		var secW:Float = (secTxt.textField != null && secTxt.textField.textWidth > 0) ? Math.ceil(secTxt.textField.textWidth) : 84;
		_contentGroup.add(secTxt);
		_contentGroup.add(OnlineUiKit.makeDivider(_mx + 28 + secW + 12, divY + 7, Std.int(Math.max(12, innerW - secW - 12)), dark ? 0x2CFFFFFF : 0x1E0F172A, _camModal));

		// 2x2 Statistics Card Grid (Rank, FP, Avg. Accuracy, Joined)
		var gridY:Float = divY + 24;
		var gap = 12;
		var tileW:Int = Math.floor((innerW - gap) * 0.5);
		var tileH = 74;
		var tileDefs:Array<{label:String, barCol:Int, valCol:Int}> = [
			{label: es ? 'RANGO GLOBAL' : 'GLOBAL RANK', barCol: OnlineUiKit.TXT_PRIMARY, valCol: OnlineUiKit.TXT_PRIMARY},
			{label: es ? 'PUNTOS' : 'RATING POINTS', barCol: OnlineUiKit.ACCENT_BLUE_TXT, valCol: OnlineUiKit.ACCENT_BLUE_TXT},
			{label: es ? 'PRECISIÓN PROM.' : 'AVG. ACCURACY', barCol: OnlineUiKit.ACCENT_GREEN_TXT, valCol: OnlineUiKit.ACCENT_GREEN_TXT},
			{label: es ? 'REGISTRO' : 'JOINED', barCol: OnlineUiKit.TXT_PRIMARY, valCol: OnlineUiKit.TXT_PRIMARY}
		];
		for (i in 0...4)
		{
			var td = tileDefs[i];
			var tx:Float = _mx + 28 + (i % 2) * (tileW + gap);
			var ty:Float = gridY + Math.floor(i / 2) * (tileH + gap);
			_contentGroup.add(OnlineUiKit.makeGlassPanel(tx, ty, tileW, tileH, insetFill, 16, insetRim, 1.0, false, _camModal));

			var bar = new FlxSprite(tx + 16, ty + 15).makeGraphic(1, 1, td.barCol, false);
			bar.setGraphicSize(3, 12);
			bar.updateHitbox();
			bar.scrollFactor.set();
			bar.cameras = [_camModal];
			_contentGroup.add(bar);

			var lblT = new FlxText(tx + 26, ty + 13, tileW - 36, td.label, 11);
			lblT.setFormat(Paths.font('loadScreenBold.ttf'), 11, OnlineUiKit.TXT_MUTED, LEFT);
			lblT.antialiasing = true;
			lblT.scrollFactor.set();
			lblT.cameras = [_camModal];
			_contentGroup.add(lblT);

			var valT = new FlxText(tx + 16, ty + 34, tileW - 28, '—', 23);
			valT.setFormat(Paths.font('loadScreenBold.ttf'), 23, td.valCol, LEFT);
			valT.antialiasing = true;
			valT.wordWrap = false;
			valT.scrollFactor.set();
			valT.cameras = [_camModal];
			_contentGroup.add(valT);
			switch (i)
			{
				case 0: _rankValTxt = valT;
				case 1: _fpValTxt = valT;
				case 2: _accValTxt = valT;
				default: _joinedValTxt = valT;
			}
		}

		// Notice line (avatar pending/reject / friend messages)
		_noticeTxt = MiuixUI.makeText(_mx + 28, gridY + tileH * 2 + gap + 6, innerW, '', 11, OnlineUiKit.ACCENT_AMBER_TXT, true, CENTER, _camModal);
		_contentGroup.add(_noticeTxt);

		// Footer subtle Matches · Wins on left + dynamic actions on right
		var footY:Float = _my + _mh - 48;
		_footerStatsTxt = MiuixUI.makeText(_mx + 28, footY + 3, 210, '', 12, OnlineUiKit.TXT_MUTED, false, LEFT, _camModal);
		_contentGroup.add(_footerStatsTxt);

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

	function layoutHeaderText(hasPhoto:Bool, role:String, isBanned:Bool = false, ?tags:Array<Dynamic> = null)
	{
		_hasAvatarPhoto = hasPhoto;
		var textX:Float = hasPhoto ? (_mx + 28 + 88 + 20) : (_mx + 28);
		var maxW:Float = (_mx + _mw - 68) - textX;

		if (_nameTxt != null)
		{
			_nameTxt.x = textX;
			_nameTxt.fieldWidth = maxW;
			_nameTxt.color = isBanned ? OnlineUiKit.ACCENT_RED_TXT : OnlineUiKit.TXT_PRIMARY;
			_nameTxt.autoSize = true;
			_nameTxt.drawFrame(true);
		}
		if (_badgeGroup != null)
		{
			for (m in _badgeGroup.members)
				if (m != null) m.destroy();
			_badgeGroup.clear();
			var nextX:Float = textX + ((_nameTxt != null && _nameTxt.textField != null && _nameTxt.textField.textWidth > 0)
				? Math.ceil(_nameTxt.textField.textWidth)
				: (_nameTxt != null ? _nameTxt.text.length * 14.5 : 0)) + 12;
			var by:Float = (_nameTxt != null ? _nameTxt.y : (_my + 36)) + 5;
			var badgeTxt:String = isBanned ? 'BANNED' : ((role != null && role.toLowerCase() == 'admin') ? 'ADMIN' : '');
			if (badgeTxt.length > 0 && _nameTxt != null)
			{
				var bw = isBanned ? 78 : 68;
				var bh = 22;
				var bx:Float = Math.min(_mx + _mw - 64 - bw, nextX);
				var bgCol = isBanned ? 0x42EF4444 : 0x34F59E0B;
				var rimCol = isBanned ? 0xCCEF4444 : 0x96F59E0B;
				var txtCol = isBanned ? 0xFFFCA5A5 : OnlineUiKit.ACCENT_AMBER_TXT;
				_badgeGroup.add(OnlineUiKit.makeGlassPanel(bx, by, bw, bh, bgCol, 11, rimCol, 1.1, false, _camModal));
				var bTxt = new FlxText(bx, by + 4, bw, badgeTxt, 11);
				bTxt.setFormat(Paths.font('loadScreenBold.ttf'), 11, txtCol, CENTER);
				bTxt.antialiasing = true;
				bTxt.scrollFactor.set();
				bTxt.cameras = [_camModal];
				_badgeGroup.add(bTxt);
				nextX = bx + bw + 6;
			}
			if (tags != null && _nameTxt != null)
				online.OnlineTagChip.renderRowToGroup(_badgeGroup, tags, nextX, by, _mx + _mw - 64, 22, 10, 6, _camModal);
		}
		if (_nameTxt != null) _nameTxt.autoSize = false;
		if (_statusTxt != null) { _statusTxt.x = textX; _statusTxt.fieldWidth = Math.max(80, maxW); }
		if (_metaTxt != null) { _metaTxt.x = textX; _metaTxt.fieldWidth = Math.max(80, maxW); }
	}

	function rebuildProfileAvatar(username:String, skin:String, avatarHash:String, pendingHash:String, ?role:String = '', isBanned:Bool = false, ?tags:Array<Dynamic> = null)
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
		var borderCol:Int = isBanned ? 0xCCEF4444 : ((pendH.length > 0) ? 0xFFF59E0B : 0xAA60A5FA);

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
			if (!isBanned) borderCol = 0xAA60A5FA;
		}

		if (photoBmp != null)
		{
			_avatarGroup.add(online.OnlineAvatarManager.makeSquirclePhotoSprite(_avCenterX, _avCenterY, 88, photoBmp, cacheTag, borderCol, OnlineUiKit.BG_CARD, _camModal));
			layoutHeaderText(true, role, isBanned, tags);
			return;
		}

		layoutHeaderText(false, role, isBanned, tags);
	}

	function applyProfile(p:OnlineUserProfile)
	{
		if (p == null) return;
		_curProfile = p;
		var es:Bool = isEs();
		var role:String = p.role != null ? p.role : '';
		var isBan:Bool = (p.banned == true);
		rebuildProfileAvatar(p.username, p.skin, p.avatarHash, p.avatarPendingHash, role, isBan, p.tags);

		var st = p.status != null ? p.status : 'offline';
		var stCol:Int = OnlineUiKit.TXT_MUTED;
		var stStr:String = (p.lastSeenAgoSec != null && p.lastSeenAgoSec > 0)
			? formatLastSeen(p.lastSeenAgoSec, es)
			: tr('online_status_offline', 'Offline');
		if (st == 'lobby')
		{
			stCol = OnlineUiKit.ACCENT_GREEN_TXT;
			stStr = tr('online_status_inroom', 'In room: {1}', [p.roomName != null && p.roomName.length > 0 ? p.roomName : p.roomId]);
		}
		else if (st == 'online')
		{
			stCol = OnlineUiKit.ACCENT_GREEN_TXT;
			stStr = es ? 'Última conexión: ahora mismo' : 'Last online: just now';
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
		if (_metaTxt != null)
		{
			var stateShort = (st == 'offline') ? (es ? 'Desconectado' : 'Offline') : 'Online';
			_metaTxt.text = 'Skin: ${formatSkinLabel(p.skin)}  ·  $stateShort';
		}

		// Bio
		if (_bioTxt != null)
		{
			var b:String = p.bio != null ? p.bio.trim() : '';
			_bioTxt.text = b.length > 0 ? b : (es ? 'Esta persona es muy floja, no escribió nada~' : 'No description written yet.');
			_bioTxt.color = b.length > 0 ? OnlineUiKit.TXT_SECONDARY : OnlineUiKit.TXT_MUTED;
		}

		// 2x2 Stats Grid
		if (_rankValTxt != null)
			_rankValTxt.text = (p.globalRank != null && p.globalRank > 0) ? '#${p.globalRank}' : '—';
		if (_fpValTxt != null)
		{
			var fpInt:Int = (p.globalFP != null && p.globalFP > 0) ? Std.int(Math.floor(p.globalFP)) : 0;
			_fpValTxt.text = (fpInt > 0) ? '$fpInt FP' : '0 FP';
		}
		if (_accValTxt != null)
		{
			if (p.avgAccuracy != null && p.avgAccuracy > 0)
			{
				var rounded = Math.round(p.avgAccuracy * 100) / 100;
				_accValTxt.text = '${rounded}%';
			}
			else
				_accValTxt.text = '—';
		}
		if (_joinedValTxt != null)
			_joinedValTxt.text = formatJoinedDate(p.createdAt);

		if (_footerStatsTxt != null)
		{
			_footerStatsTxt.text = es
				? 'Partidas: ${p.matches}  ·  Victorias: ${p.wins}'
				: 'Matches: ${p.matches}  ·  Wins: ${p.wins}';
		}

		if (_actionGroup == null) return;
		for (m in _actionGroup.members)
			if (m != null) m.destroy();
		_actionGroup.clear();

		var btnH = 38;
		var btnY:Float = _my + _mh - 56;
		var btns:Array<{label:String, col1:Int, col2:Int, softRed:Bool, w:Int, cb:Void->Void}> = [];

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
				label: es ? 'Foto' : 'Photo',
				col1: 0xFF277AF7, col2: 0xFF3E8BFF, softRed: false, w: 94,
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
							rebuildProfileAvatar(_curProfile.username, _curProfile.skin, _curProfile.avatarHash, _curProfile.avatarPendingHash, _curProfile.role, _curProfile.banned == true, _curProfile.tags);
					});
				}
			});
			var hasSelfPhoto:Bool = ((p.avatarHash != null && p.avatarHash.length > 0) || (p.avatarPendingHash != null && p.avatarPendingHash.length > 0));
			if (hasSelfPhoto)
			{
				btns.push({
					label: es ? 'Quitar' : 'Remove',
					col1: 0x34DC2626, col2: 0x52DC2626, softRed: true, w: 92,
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
				label: es ? 'Invitar' : 'Invite',
				col1: 0xFF277AF7, col2: 0xFF3E8BFF, softRed: false, w: 96,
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
				label: es ? 'Unirse' : 'Join',
				col1: 0xFF22C55E, col2: 0xFF34D36E, softRed: false, w: 94,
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
				label: p.hasPendingIn == true ? (es ? 'Aceptar' : 'Accept') : (es ? '+ Amigo' : '+ Friend'),
				col1: 0xFF277AF7, col2: 0xFF3E8BFF, softRed: false, w: 124,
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
				label: es ? 'Reportar' : 'Report',
				col1: 0x34DC2626, col2: 0x52DC2626, softRed: true, w: 96,
				cb: function()
				{
					FlxG.sound.play(Paths.sound('scrollMenu'), 0.5);
					persistentUpdate = false;
					openSubState(new OnlineReportSubState('user', '@' + p.username));
				}
			});
		}

		var curRightX:Float = _mx + _mw - 28;
		var i:Int = btns.length - 1;
		while (i >= 0)
		{
			var info = btns[i];
			curRightX -= info.w;
			var b = info.softRed
				? OnlineUiKit.styleMiuixDangerSoft(
					new MiuixButton(curRightX, btnY, info.w, btnH, info.label, info.cb, info.col1, info.col2, OnlineUiKit.ACCENT_RED_TXT, 12, 13, _camModal),
					12)
				: OnlineUiKit.styleModernButton(
					new MiuixButton(curRightX, btnY, info.w, btnH, info.label, info.cb, info.col1, info.col2, 0xFFFFFFFF, 12, 13, _camModal),
					info.col1, info.col2, 0x4EFFFFFF, 0xFFFFFFFF, 12);
			_actionGroup.add(b);
			curRightX -= 8;
			i--;
		}

		var closeW = 92;
		curRightX -= closeW;
		if (curRightX < _mx + 190 && _footerStatsTxt != null)
			_footerStatsTxt.fieldWidth = Math.max(90, curRightX - (_mx + 34));
		var closeBottom = OnlineUiKit.styleMiuixSecondary(
			new MiuixButton(curRightX, btnY, closeW, btnH, es ? 'Cerrar' : 'Close', function() finish(),
				OnlineUiKit.isDarkMode ? 0x1EFFFFFF : 0x120F172A, OnlineUiKit.isDarkMode ? 0x36FFFFFF : 0x220F172A, OnlineUiKit.TXT_PRIMARY, 12, 13, _camModal),
			12);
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

	override function update(elapsed:Float)
	{
		super.update(elapsed);
		if (_curProfile != null && online.OnlineAvatarManager.version != _lastAvatarVer)
			rebuildProfileAvatar(_curProfile.username, _curProfile.skin, _curProfile.avatarHash, _curProfile.avatarPendingHash, _curProfile.role, _curProfile.banned == true, _curProfile.tags);
		if (controls.BACK || FlxG.keys.justPressed.ESCAPE #if android || FlxG.android.justReleased.BACK #end)
		{
			FlxG.sound.play(Paths.sound('cancelMenu'), 0.55);
			finish();
		}
	}
}
