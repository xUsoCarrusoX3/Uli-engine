package com.ulisegas.ulisegasengine;

import android.Manifest;
import android.app.Activity;
import android.app.ActivityManager;
import android.app.Dialog;
import android.content.ComponentCallbacks2;
import android.content.ComponentName;
import android.content.Context;
import android.content.DialogInterface;
import android.content.Intent;
import android.content.ServiceConnection;
import android.content.pm.PackageManager;
import android.database.Cursor;
import android.graphics.Color;
import android.graphics.drawable.ColorDrawable;
import android.graphics.drawable.GradientDrawable;
import android.net.Uri;
import android.net.wifi.WifiManager;
import android.os.Binder;
import android.os.Build;
import android.os.Bundle;
import android.os.Environment;
import android.os.Handler;
import android.os.IBinder;
import android.os.IInterface;
import android.os.Looper;
import android.os.Parcel;
import android.os.RemoteException;
import android.os.VibrationEffect;
import android.os.Vibrator;
import android.os.VibratorManager;
import android.provider.OpenableColumns;
import android.provider.Settings;
import android.text.Editable;
import android.text.InputFilter;
import android.text.InputType;
import android.text.TextWatcher;
import android.util.Log;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.KeyEvent;
import android.view.View;
import android.view.Window;
import android.view.WindowManager;
import android.view.inputmethod.EditorInfo;
import android.view.inputmethod.InputMethodManager;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.TextView;

import net.sf.sevenzipjbinding.ExtractOperationResult;
import net.sf.sevenzipjbinding.IInArchive;
import net.sf.sevenzipjbinding.ISequentialOutStream;
import net.sf.sevenzipjbinding.SevenZip;
import net.sf.sevenzipjbinding.SevenZipException;
import net.sf.sevenzipjbinding.impl.RandomAccessFileInStream;
import net.sf.sevenzipjbinding.simple.ISimpleInArchive;
import net.sf.sevenzipjbinding.simple.ISimpleInArchiveItem;

import org.json.JSONArray;
import org.json.JSONObject;

import java.io.BufferedOutputStream;
import java.io.BufferedReader;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.io.InputStreamReader;
import java.io.PrintWriter;
import java.io.RandomAccessFile;
import java.io.StringWriter;
import java.net.HttpURLConnection;
import java.net.Inet4Address;
import java.net.InetAddress;
import java.net.InterfaceAddress;
import java.net.NetworkInterface;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import java.text.SimpleDateFormat;
import java.util.Date;
import java.util.Enumeration;
import java.util.HashMap;
import java.util.HashSet;
import java.util.Locale;
import java.util.Set;
import java.util.concurrent.ConcurrentHashMap;
import java.util.zip.CRC32;
import java.util.zip.ZipEntry;
import java.util.zip.ZipFile;

public class MainActivity extends org.haxe.lime.GameActivity {
	private static MainActivity instance;
	private static Context appContext;
	public static Context getAppContext() { return instance != null ? instance : appContext; }
	private static volatile boolean crashLaunched = false;
	private static volatile boolean lastStorageGranted = false;

	// Native in-app APK self-updater state
	private static final Object updateLock = new Object();
	private static volatile boolean updateActive = false;
	private static volatile boolean updateCancelled = false;
	private static volatile String updatePhase = "idle";
	private static volatile String updateStatusText = "";
	private static volatile String updateError = "";
	private static volatile int updatePercent = 0;
	private static volatile long updateBytesDone = 0L;
	private static volatile long updateTotalBytes = 0L;
	private static volatile double updateSpeedBps = 0.0;
	private static volatile File pendingUpdateApkFile = null;
	private static volatile boolean waitingInstallPermission = false;
	private static volatile boolean storagePermissionJustGranted = false;
	private static final int REQ_STORAGE_PERMISSIONS = 1001;
	private static final int REQ_RECORD_AUDIO = 1002;
	private static volatile boolean recordAudioJustGranted = false;
	private static volatile boolean recordAudioDenied = false;
	private static final int REQ_IMPORT_MOD_ARCHIVE = 2001;
	private static final int REQ_PICK_STAGE_ASSET = 2002;
	private static final int REQ_SAVE_STAGE_FILE = 2003;
	private static volatile String pendingImportArchivePath = null;
	private static volatile boolean pendingImportCancelled = false;
	private static volatile String pendingImportError = null;
	private static volatile String pendingStageAssetPath = null;
	private static volatile boolean pendingStageAssetCancelled = false;
	private static volatile String pendingStageAssetError = null;
	private static volatile String pendingStageSaveContent = null;
	private static volatile String pendingStageSaveResult = null;
	private static volatile boolean pendingStageSaveCancelled = false;
	private static volatile String pendingStageSaveError = null;
	private static volatile boolean pendingExternalArchiveActive = false;
	private static volatile String pendingExternalArchivePath = null;
	private static volatile String pendingExternalArchiveError = null;
	private static volatile boolean sevenZipInitialized = false;
	private static final Object lanLockGuard = new Object();
	private static WifiManager.MulticastLock lanMulticastLock = null;

	// Native Discord Social SDK IPC constants (bound directly to official com.discord app)
	private static final String DISCORD_RPC_TAG = "UlisegasDiscordRPC";
	private static final String DISCORD_RPC_ACTION = "com.discord.socialsdk.rpc.IDiscordRpcService";
	private static final String DISCORD_RPC_SERVICE_DESC = "com.discord.socialsdk.rpc.IDiscordRpcService";
	private static final String DISCORD_RPC_CONN_DESC = "com.discord.socialsdk.rpc.IDiscordRpcConnection";
	private static final String DISCORD_RPC_CALLBACK_DESC = "com.discord.socialsdk.rpc.IDiscordRpcCallback";
	private static final String[] DISCORD_PACKAGES = new String[] { "com.discord", "com.discord.debug" };

	private static final long DEFAULT_DISCORD_APP_ID = 1571678438950043708L;
	private static final String DEFAULT_DISCORD_APP_NAME = "Uli Engine";
	private static final ConcurrentHashMap<Long, String> discordAppNames = new ConcurrentHashMap<Long, String>();
	private static final ConcurrentHashMap<Long, HashMap<String, String>> discordAppAssets = new ConcurrentHashMap<Long, HashMap<String, String>>();
	private static final ConcurrentHashMap<Long, Boolean> discordMetaFetching = new ConcurrentHashMap<Long, Boolean>();
	static {
		discordAppNames.put(DEFAULT_DISCORD_APP_ID, DEFAULT_DISCORD_APP_NAME);
	}

	private static final Handler mainHandler = new Handler(Looper.getMainLooper());
	private static boolean discordBound = false;
	private static boolean discordReady = false;
	private static long discordAppId = DEFAULT_DISCORD_APP_ID;
	private static String discordFallbackName = DEFAULT_DISCORD_APP_NAME;
	private static IBinder discordConnectionBinder = null;
	private static String pendingActivityFrame = null;
	private static int discordNonceCounter = 1;
	private static boolean hasLastPresence = false;
	private static String lastRpcDetails = "";
	private static String lastRpcState = "";
	private static String lastRpcSmallKey = "";
	private static String lastRpcLargeKey = "";
	private static String lastRpcLargeText = "";
	private static int lastRpcStartSec = 0;
	private static int lastRpcEndSec = 0;
	private static long lastDiscordReconnectAtMs = 0L;
	private static boolean discordReconnectScheduled = false;
	private static boolean discordFlushScheduled = false;
	private static volatile boolean activityInForeground = true;

	private static final Runnable discordReconnectRunnable = new Runnable() {
		@Override
		public void run() {
			discordReconnectScheduled = false;
			if (!hasLastPresence || !activityInForeground) return;
			if (isDiscordConnectionAlive()) {
				if (pendingActivityFrame != null) sendDiscordFrameInternal(pendingActivityFrame);
				return;
			}
			connectDiscordRpcInternal(discordAppId, discordFallbackName);
		}
	};

	private static final Runnable discordFlushRunnable = new Runnable() {
		@Override
		public void run() {
			discordFlushScheduled = false;
			if (!hasLastPresence || !activityInForeground) return;
			rebuildAndSendPendingActivity();
		}
	};

	private static boolean isDiscordConnectionAlive() {
		if (discordConnectionBinder == null) return false;
		try {
			return discordConnectionBinder.isBinderAlive();
		} catch (Throwable ignored) {
			return false;
		}
	}

	private static void scheduleDiscordReconnect(long delayMs) {
		if (!hasLastPresence || !activityInForeground || discordReconnectScheduled) return;
		long now = System.currentTimeMillis();
		long minDelay = Math.max(delayMs, 1500L - (now - lastDiscordReconnectAtMs));
		if (minDelay < 150L) minDelay = 150L;
		discordReconnectScheduled = true;
		mainHandler.postDelayed(discordReconnectRunnable, minDelay);
	}

	private static final Binder discordCallbackBinder = new Binder() {
		{
			attachInterface(new IInterface() {
				@Override
				public IBinder asBinder() {
					return discordCallbackBinder;
				}
			}, DISCORD_RPC_CALLBACK_DESC);
		}

		@Override
		protected boolean onTransact(int code, Parcel data, Parcel reply, int flags) throws RemoteException {
			if (code >= 1 && code <= 0x00ffffff) {
				data.enforceInterface(DISCORD_RPC_CALLBACK_DESC);
			}
			if (code == INTERFACE_TRANSACTION) {
				if (reply != null) reply.writeString(DISCORD_RPC_CALLBACK_DESC);
				return true;
			}
			if (code == 1) { // onFrame(String frame)
				final String frame = data.readString();
				if (reply != null) reply.writeNoException();
				mainHandler.post(new Runnable() {
					@Override
					public void run() {
						if (frame != null && frame.contains("\"READY\"")) {
							discordReady = true;
							if (pendingActivityFrame != null) {
								sendDiscordFrameInternal(pendingActivityFrame);
							}
						}
					}
				});
				return true;
			} else if (code == 2) { // onClose(int code, String message)
				final int closeCode = data.readInt();
				final String closeMsg = data.readString();
				if (reply != null) reply.writeNoException();
				Log.w(DISCORD_RPC_TAG, "Discord RPC closed (" + closeCode + "): " + closeMsg);
				mainHandler.post(new Runnable() {
					@Override
					public void run() {
						// Properly unbind stale service; do not tight-loop when Discord rejects auth (retry on resume)
						shutdownDiscordRpcInternal(false);
						boolean authRejected = (closeCode == 1000 && closeMsg != null && closeMsg.toLowerCase().contains("auth"));
						if (hasLastPresence && !authRejected) {
							scheduleDiscordReconnect(15000L);
						}
					}
				});
				return true;
			}
			return super.onTransact(code, data, reply, flags);
		}
	};

	private static final ServiceConnection discordServiceConnection = new ServiceConnection() {
		@Override
		public void onServiceConnected(ComponentName name, IBinder service) {
			if (service == null) return;
			Parcel data = Parcel.obtain();
			Parcel reply = Parcel.obtain();
			try {
				data.writeInterfaceToken(DISCORD_RPC_SERVICE_DESC);
				data.writeLong(discordAppId);
				data.writeString("1");
				data.writeStrongBinder(discordCallbackBinder);
				service.transact(1, data, reply, 0); // IDiscordRpcService.connect(long, String, IDiscordRpcCallback)
				reply.readException();
				discordConnectionBinder = reply.readStrongBinder();
				if (discordConnectionBinder != null && hasLastPresence) {
					if (pendingActivityFrame == null) {
						rebuildAndSendPendingActivity();
					} else {
						sendDiscordFrameInternal(pendingActivityFrame);
					}
				}
			} catch (Throwable t) {
				Log.e(DISCORD_RPC_TAG, "Failed to handshake with Discord RPC service", t);
				shutdownDiscordRpcInternal(false);
				if (hasLastPresence) scheduleDiscordReconnect(2000L);
			} finally {
				reply.recycle();
				data.recycle();
			}
		}

		@Override
		public void onServiceDisconnected(ComponentName name) {
			discordReady = false;
			discordConnectionBinder = null;
			discordBound = false;
			if (hasLastPresence) scheduleDiscordReconnect(1500L);
		}

		@Override
		public void onBindingDied(ComponentName name) {
			shutdownDiscordRpcInternal(false);
			if (hasLastPresence) scheduleDiscordReconnect(1500L);
		}

		@Override
		public void onNullBinding(ComponentName name) {
			shutdownDiscordRpcInternal(false);
		}
	};

	private static native void nativeCrashInit(String crashDir, String internalCrashDir);

	@Override
	protected void onCreate(Bundle savedInstanceState) {
		instance = this;
		appContext = getApplicationContext();
		lastStorageGranted = hasStoragePermissionInternal(this);
		installJavaCrashHandler();
		super.onCreate(savedInstanceState);
		applyCutoutFullscreen();
		handleIncomingArchiveIntent(getIntent());
		handleBenchIntent(getIntent());
		checkAndShowPendingCrashReport();
	}

	@Override
	protected void onNewIntent(Intent intent) {
		super.onNewIntent(intent);
		setIntent(intent);
		handleIncomingArchiveIntent(intent);
		handleBenchIntent(intent);
	}

	@Override
	protected void onResume() {
		super.onResume();
		activityInForeground = true;
		updateStorageGrantTransition();
		if (waitingInstallPermission && pendingUpdateApkFile != null && pendingUpdateApkFile.isFile()) {
			if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O || getPackageManager().canRequestPackageInstalls()) {
				waitingInstallPermission = false;
				launchApkInstaller(pendingUpdateApkFile);
			}
		}
		// Refresh Discord RPC when returning to foreground (re-binds cleanly after onStop disconnect)
		if (hasLastPresence) {
			mainHandler.post(new Runnable() {
				@Override
				public void run() {
					if (!hasLastPresence || !activityInForeground) return;
					if (!isDiscordConnectionAlive()) {
						connectDiscordRpcInternal(discordAppId, discordFallbackName);
					} else {
						rebuildAndSendPendingActivity();
					}
				}
			});
		}
	}

	@Override
	public void onRequestPermissionsResult(int requestCode, String[] permissions, int[] grantResults) {
		super.onRequestPermissionsResult(requestCode, permissions, grantResults);
		if (requestCode == REQ_STORAGE_PERMISSIONS) {
			updateStorageGrantTransition();
		} else if (requestCode == REQ_RECORD_AUDIO) {
			boolean granted = (grantResults != null && grantResults.length > 0 && grantResults[0] == PackageManager.PERMISSION_GRANTED);
			if (granted) {
				recordAudioJustGranted = true;
				recordAudioDenied = false;
			} else {
				recordAudioDenied = true;
			}
		}
	}

	public static void requestRecordAudioPermission() {
		recordAudioJustGranted = false;
		recordAudioDenied = false;
		mainHandler.post(new Runnable() {
			@Override
			public void run() {
				final MainActivity act = instance;
				if (act == null) return;
				if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) {
					recordAudioJustGranted = true;
					return;
				}
				if (act.checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED) {
					recordAudioJustGranted = true;
					return;
				}
				try {
					act.requestPermissions(new String[] { Manifest.permission.RECORD_AUDIO }, REQ_RECORD_AUDIO);
				} catch (Throwable t) {
					Log.e("UliVoiceCapture", "requestRecordAudioPermission failed", t);
					recordAudioDenied = true;
				}
			}
		});
	}

	public static boolean consumeRecordAudioJustGranted() {
		boolean v = recordAudioJustGranted;
		recordAudioJustGranted = false;
		return v;
	}

	public static boolean consumeRecordAudioDenied() {
		boolean v = recordAudioDenied;
		recordAudioDenied = false;
		return v;
	}

	@Override
	protected void onActivityResult(int requestCode, int resultCode, Intent data) {
		super.onActivityResult(requestCode, resultCode, data);
		if (requestCode == REQ_IMPORT_MOD_ARCHIVE) {
			if (resultCode != Activity.RESULT_OK || data == null || data.getData() == null) {
				pendingImportCancelled = true;
				return;
			}
			final Uri uri = data.getData();
			new Thread(new Runnable() {
				@Override
				public void run() {
					copyPickedArchiveToCache(uri);
				}
			}, "UlisegasModPickerCopy").start();
		} else if (requestCode == REQ_PICK_STAGE_ASSET) {
			if (resultCode != Activity.RESULT_OK || data == null || data.getData() == null) {
				pendingStageAssetCancelled = true;
				return;
			}
			final Uri uri = data.getData();
			new Thread(new Runnable() {
				@Override
				public void run() {
					copyStageAssetUriToCache(uri);
				}
			}, "UlisegasStageAssetCopy").start();
		} else if (requestCode == REQ_SAVE_STAGE_FILE) {
			if (resultCode != Activity.RESULT_OK || data == null || data.getData() == null) {
				pendingStageSaveContent = null;
				pendingStageSaveCancelled = true;
				return;
			}
			final Uri uri = data.getData();
			final String contentToWrite = pendingStageSaveContent;
			pendingStageSaveContent = null;
			new Thread(new Runnable() {
				@Override
				public void run() {
					writeStageFileToUri(uri, contentToWrite);
				}
			}, "UlisegasStageSaveWrite").start();
		}
	}

	public static void openStageFileSaver(final String suggestedFileName, final String mimeType, final String contentUtf8) {
		pendingStageSaveContent = (contentUtf8 != null) ? contentUtf8 : "";
		pendingStageSaveResult = null;
		pendingStageSaveCancelled = false;
		pendingStageSaveError = null;
		mainHandler.post(new Runnable() {
			@Override
			public void run() {
				final MainActivity act = instance;
				if (act == null) {
					pendingStageSaveError = "Activity unavailable";
					return;
				}
				try {
					Intent intent = new Intent(Intent.ACTION_CREATE_DOCUMENT);
					intent.addCategory(Intent.CATEGORY_OPENABLE);
					intent.setType((mimeType != null && !mimeType.trim().isEmpty()) ? mimeType.trim() : "*/*");
					String title = (suggestedFileName != null && !suggestedFileName.trim().isEmpty()) ? suggestedFileName.trim() : "stage.json";
					intent.putExtra(Intent.EXTRA_TITLE, title);
					act.startActivityForResult(intent, REQ_SAVE_STAGE_FILE);
				} catch (Throwable t) {
					Log.e("UlisegasStageAsset", "openStageFileSaver failed", t);
					pendingStageSaveError = "Could not open Android file saver: " + t.getMessage();
				}
			}
		});
	}

	public static String consumePendingStageSaveResult() {
		String r = pendingStageSaveResult;
		pendingStageSaveResult = null;
		return (r != null) ? r : "";
	}

	public static boolean consumeStageSaveCancelled() {
		boolean c = pendingStageSaveCancelled;
		pendingStageSaveCancelled = false;
		return c;
	}

	public static String consumeStageSaveError() {
		String e = pendingStageSaveError;
		pendingStageSaveError = null;
		return (e != null) ? e : "";
	}

	private static void writeStageFileToUri(Uri uri, String contentUtf8) {
		Context ctx = (instance != null) ? instance : appContext;
		if (ctx == null || uri == null) {
			pendingStageSaveError = "Invalid save destination URI";
			return;
		}
		try (java.io.OutputStream os = ctx.getContentResolver().openOutputStream(uri, "wt")) {
			if (os == null) {
				pendingStageSaveError = "Could not open destination file for writing";
				return;
			}
			byte[] bytes = (contentUtf8 != null ? contentUtf8 : "").getBytes(StandardCharsets.UTF_8);
			os.write(bytes);
			os.flush();
			String displayName = null;
			Cursor cursor = null;
			try {
				cursor = ctx.getContentResolver().query(uri, new String[] { OpenableColumns.DISPLAY_NAME }, null, null, null);
				if (cursor != null && cursor.moveToFirst()) {
					displayName = cursor.getString(0);
				}
			} catch (Throwable ignored) {
			} finally {
				if (cursor != null) cursor.close();
			}
			pendingStageSaveResult = (displayName != null && !displayName.trim().isEmpty()) ? displayName.trim() : uri.getLastPathSegment();
		} catch (Throwable t) {
			Log.e("UlisegasStageAsset", "writeStageFileToUri failed", t);
			pendingStageSaveError = "Failed exporting stage file: " + t.getMessage();
		}
	}

	public static void openStageAssetPicker(final String filterMode) {
		pendingStageAssetPath = null;
		pendingStageAssetCancelled = false;
		pendingStageAssetError = null;
		mainHandler.post(new Runnable() {
			@Override
			public void run() {
				final MainActivity act = instance;
				if (act == null) {
					pendingStageAssetError = "Activity unavailable";
					return;
				}
				try {
					Intent intent = new Intent(Intent.ACTION_OPEN_DOCUMENT);
					intent.addCategory(Intent.CATEGORY_OPENABLE);
					if ("image".equalsIgnoreCase(filterMode)) {
						intent.setType("image/*");
						intent.putExtra(Intent.EXTRA_MIME_TYPES, new String[] { "image/jpeg", "image/png", "image/webp", "image/*" });
					} else if ("png".equalsIgnoreCase(filterMode)) {
						intent.setType("image/png");
						intent.putExtra(Intent.EXTRA_MIME_TYPES, new String[] { "image/png", "image/*" });
					} else if ("xml".equalsIgnoreCase(filterMode)) {
						intent.setType("*/*");
						intent.putExtra(Intent.EXTRA_MIME_TYPES, new String[] { "text/xml", "application/xml", "text/plain", "application/json", "*/*" });
					} else {
						intent.setType("*/*");
					}
					act.startActivityForResult(intent, REQ_PICK_STAGE_ASSET);
				} catch (Throwable t) {
					Log.e("UlisegasStageAsset", "openStageAssetPicker failed", t);
					pendingStageAssetError = "Could not open file picker: " + t.getMessage();
				}
			}
		});
	}

	public static String consumePendingStageAssetPath() {
		String p = pendingStageAssetPath;
		pendingStageAssetPath = null;
		return (p != null) ? p : "";
	}

	public static boolean consumeStageAssetCancelled() {
		boolean c = pendingStageAssetCancelled;
		pendingStageAssetCancelled = false;
		return c;
	}

	public static String consumeStageAssetError() {
		String e = pendingStageAssetError;
		pendingStageAssetError = null;
		return (e != null) ? e : "";
	}

	private static void copyStageAssetUriToCache(Uri uri) {
		Context ctx = (instance != null) ? instance : appContext;
		if (ctx == null || uri == null) {
			pendingStageAssetError = "Invalid asset URI";
			return;
		}
		String fileName = null;
		Cursor cursor = null;
		try {
			cursor = ctx.getContentResolver().query(uri, null, null, null, null);
			if (cursor != null && cursor.moveToFirst()) {
				int idx = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME);
				if (idx >= 0) {
					String name = cursor.getString(idx);
					if (name != null && !name.trim().isEmpty()) fileName = name.trim();
				}
			}
		} catch (Throwable ignored) {
		} finally {
			if (cursor != null) {
				try { cursor.close(); } catch (Throwable ignored) {}
			}
		}
		if (fileName == null || fileName.isEmpty()) {
			String seg = uri.getLastPathSegment();
			if (seg != null && !seg.trim().isEmpty()) {
				int slash = seg.lastIndexOf('/');
				fileName = (slash >= 0) ? seg.substring(slash + 1) : seg;
			}
		}
		if (fileName == null || fileName.trim().isEmpty()) fileName = "stage_asset.png";
		fileName = fileName.replaceAll("[^a-zA-Z0-9._ -]", "_");

		File cacheDir = new File(ctx.getCacheDir(), "stage_asset_cache");
		if (!cacheDir.exists()) cacheDir.mkdirs();
		File outFile = new File(cacheDir, fileName);
		try (InputStream is = ctx.getContentResolver().openInputStream(uri);
			 FileOutputStream fos = new FileOutputStream(outFile)) {
			if (is == null) {
				pendingStageAssetError = "Could not open asset stream";
				return;
			}
			byte[] buf = new byte[65536];
			int read;
			while ((read = is.read(buf)) != -1) {
				fos.write(buf, 0, read);
			}
			fos.flush();
			pendingStageAssetPath = outFile.getAbsolutePath();
		} catch (Throwable t) {
			Log.e("UlisegasStageAsset", "copyStageAssetUriToCache failed", t);
			pendingStageAssetError = "Could not copy asset: " + t.getMessage();
		}
	}

	public static void openModArchivePicker() {
		pendingImportArchivePath = null;
		pendingImportCancelled = false;
		pendingImportError = null;
		mainHandler.post(new Runnable() {
			@Override
			public void run() {
				final MainActivity act = instance;
				if (act == null) {
					pendingImportError = "Activity unavailable";
					return;
				}
				try {
					Intent intent = new Intent(Intent.ACTION_OPEN_DOCUMENT);
					intent.addCategory(Intent.CATEGORY_OPENABLE);
					intent.setType("*/*");
					intent.putExtra(Intent.EXTRA_MIME_TYPES, new String[] {
						"application/zip",
						"application/x-zip-compressed",
						"application/vnd.rar",
						"application/x-rar-compressed",
						"application/x-7z-compressed",
						"application/octet-stream"
					});
					act.startActivityForResult(intent, REQ_IMPORT_MOD_ARCHIVE);
				} catch (Throwable t) {
					Log.e("UlisegasModImport", "openModArchivePicker failed", t);
					pendingImportError = "Could not open file picker: " + t.getMessage();
				}
			}
		});
	}

	public static String consumePendingImportArchivePath() {
		String p = pendingImportArchivePath;
		pendingImportArchivePath = null;
		return (p != null) ? p : "";
	}

	public static boolean consumeImportCancelled() {
		boolean c = pendingImportCancelled;
		pendingImportCancelled = false;
		return c;
	}

	public static String consumeImportError() {
		String e = pendingImportError;
		pendingImportError = null;
		return (e != null) ? e : "";
	}

	private static void handleIncomingArchiveIntent(Intent intent) {
		if (intent == null) return;
		if ((intent.getFlags() & Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY) != 0) return;

		String action = intent.getAction();
		Uri uri = null;
		if (Intent.ACTION_VIEW.equals(action)) {
			uri = intent.getData();
		} else if (Intent.ACTION_SEND.equals(action)) {
			uri = intent.getParcelableExtra(Intent.EXTRA_STREAM);
		}
		if (uri == null) return;

		intent.setAction(null);
		intent.setData(null);

		pendingExternalArchiveActive = true;
		pendingExternalArchivePath = null;
		pendingExternalArchiveError = null;

		final Uri targetUri = uri;
		new Thread(new Runnable() {
			@Override
			public void run() {
				copyArchiveUriToCache(targetUri, true);
			}
		}, "UlisegasExternalArchiveCopy").start();
	}

	public static boolean hasPendingExternalArchive() {
		return pendingExternalArchiveActive;
	}

	public static String consumePendingExternalArchivePath() {
		String p = pendingExternalArchivePath;
		if (p != null) {
			pendingExternalArchivePath = null;
			pendingExternalArchiveActive = false;
			return p;
		}
		return "";
	}

	public static String consumeExternalArchiveError() {
		String e = pendingExternalArchiveError;
		if (e != null) {
			pendingExternalArchiveError = null;
			pendingExternalArchiveActive = false;
			return e;
		}
		return "";
	}

	private static void copyPickedArchiveToCache(Uri uri) {
		copyArchiveUriToCache(uri, false);
	}

	private static void copyArchiveUriToCache(Uri uri, boolean isExternal) {
		Context ctx = (instance != null) ? instance : appContext;
		if (ctx == null || uri == null) {
			if (isExternal) {
				pendingExternalArchiveError = "Invalid archive URI";
			} else {
				pendingImportError = "Invalid archive URI";
			}
			return;
		}
		String fileName = null;
		Cursor cursor = null;
		try {
			cursor = ctx.getContentResolver().query(uri, null, null, null, null);
			if (cursor != null && cursor.moveToFirst()) {
				int idx = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME);
				if (idx >= 0) {
					String name = cursor.getString(idx);
					if (name != null && !name.trim().isEmpty()) {
						fileName = name.trim();
					}
				}
			}
		} catch (Throwable ignored) {
		} finally {
			if (cursor != null) {
				try { cursor.close(); } catch (Throwable ignored) {}
			}
		}
		if (fileName == null || fileName.isEmpty()) {
			String seg = uri.getLastPathSegment();
			if (seg != null && !seg.trim().isEmpty()) {
				int slash = seg.lastIndexOf('/');
				fileName = (slash >= 0) ? seg.substring(slash + 1) : seg;
			}
		}
		if (fileName == null || fileName.trim().isEmpty()) {
			fileName = "mod_archive.zip";
		}

		fileName = fileName.replaceAll("[^a-zA-Z0-9._ -]", "_");
		File cacheDir = new File(ctx.getCacheDir(), isExternal ? "external_import_cache" : "import_mod_cache");
		if (!cacheDir.exists()) cacheDir.mkdirs();
		// Clean old leftover imports
		File[] oldFiles = cacheDir.listFiles();
		if (oldFiles != null) {
			for (File f : oldFiles) {
				try { f.delete(); } catch (Throwable ignored) {}
			}
		}

		File outFile = new File(cacheDir, fileName);
		try (InputStream is = ctx.getContentResolver().openInputStream(uri);
			 FileOutputStream fos = new FileOutputStream(outFile)) {
			if (is == null) {
				if (isExternal) pendingExternalArchiveError = "Could not read selected file stream";
				else pendingImportError = "Could not read selected file stream";
				return;
			}
			byte[] buf = new byte[65536];
			int read;
			while ((read = is.read(buf)) != -1) {
				fos.write(buf, 0, read);
			}
			fos.flush();
			if (isExternal) pendingExternalArchivePath = outFile.getAbsolutePath();
			else pendingImportArchivePath = outFile.getAbsolutePath();
		} catch (Throwable t) {
			Log.e("UlisegasModImport", "copyArchiveUriToCache failed", t);
			if (isExternal) pendingExternalArchiveError = "Could not read archive: " + t.getMessage();
			else pendingImportError = "Could not read archive: " + t.getMessage();
		}
	}

	private static synchronized boolean ensureSevenZipReady() {
		if (sevenZipInitialized) return true;
		try {
			SevenZip.initSevenZipFromPlatformJAR();
			sevenZipInitialized = true;
			return true;
		} catch (Throwable t) {
			Log.w("UlisegasModImport", "SevenZip init failed, Zip fallback only", t);
			return false;
		}
	}

	public static String listModArchiveEntries(final String archivePath) {
		if (archivePath == null || archivePath.isEmpty()) {
			return "{\"error\":\"Empty archive path\"}";
		}
		if (ensureSevenZipReady()) {
			try (RandomAccessFile raf = new RandomAccessFile(archivePath, "r");
				 IInArchive inArchive = SevenZip.openInArchive(null, new RandomAccessFileInStream(raf))) {
				ISimpleInArchive simple = inArchive.getSimpleInterface();
				JSONArray arr = new JSONArray();
				for (ISimpleInArchiveItem item : simple.getArchiveItems()) {
					String path = item.getPath();
					if (path == null) continue;
					JSONObject obj = new JSONObject();
					obj.put("p", path);
					obj.put("s", item.getSize() != null ? item.getSize() : 0L);
					obj.put("d", item.isFolder());
					arr.put(obj);
				}
				JSONObject res = new JSONObject();
				res.put("entries", arr);
				return res.toString();
			} catch (Throwable t) {
				Log.w("UlisegasModImport", "SevenZip list failed, trying ZipFile fallback", t);
				if (!archivePath.toLowerCase(Locale.US).endsWith(".zip")) {
					return "{\"error\":\"Could not open archive: " + escapeJsonError(t.getMessage()) + "\"}";
				}
			}
		}
		// Standard ZipFile fallback
		try (ZipFile zf = new ZipFile(archivePath)) {
			JSONArray arr = new JSONArray();
			Enumeration<? extends ZipEntry> en = zf.entries();
			while (en.hasMoreElements()) {
				ZipEntry e = en.nextElement();
				JSONObject obj = new JSONObject();
				obj.put("p", e.getName());
				obj.put("s", Math.max(0L, e.getSize()));
				obj.put("d", e.isDirectory());
				arr.put(obj);
			}
			JSONObject res = new JSONObject();
			res.put("entries", arr);
			return res.toString();
		} catch (Throwable t) {
			return "{\"error\":\"Unsupported or corrupted archive: " + escapeJsonError(t.getMessage()) + "\"}";
		}
	}

	public static String extractModArchiveEntries(final String archivePath, final String stripPrefix, final String destDirPath, final String onlyRelPathsJson) {
		if (archivePath == null || destDirPath == null) {
			return "Invalid parameters";
		}
		final String prefix = (stripPrefix != null) ? stripPrefix.replace('\\', '/') : "";
		final Set<String> onlySet;
		if (onlyRelPathsJson != null && !onlyRelPathsJson.trim().isEmpty()) {
			onlySet = new HashSet<>();
			try {
				JSONArray arr = new JSONArray(onlyRelPathsJson);
				for (int i = 0; i < arr.length(); i++) {
					onlySet.add(arr.getString(i).toLowerCase(Locale.US));
				}
			} catch (Throwable t) {
				return "Invalid filter JSON: " + t.getMessage();
			}
		} else {
			onlySet = null;
		}

		final File destRoot = new File(destDirPath);
		if (!destRoot.exists() && !destRoot.mkdirs()) {
			return "Cannot create directory: " + destDirPath;
		}
		final String canonicalRoot;
		try {
			canonicalRoot = destRoot.getCanonicalPath() + File.separator;
		} catch (Throwable t) {
			return "Invalid destination directory: " + t.getMessage();
		}

		if (ensureSevenZipReady()) {
			try (RandomAccessFile raf = new RandomAccessFile(archivePath, "r");
				 IInArchive inArchive = SevenZip.openInArchive(null, new RandomAccessFileInStream(raf))) {
				ISimpleInArchive simple = inArchive.getSimpleInterface();
				for (ISimpleInArchiveItem item : simple.getArchiveItems()) {
					if (item.isFolder()) continue;
					String norm = normalizeArchiveEntryPath(item.getPath());
					if (norm == null || norm.isEmpty() || shouldIgnoreArchivePath(norm)) continue;
					if (!prefix.isEmpty()) {
						if (!norm.startsWith(prefix)) continue;
						norm = norm.substring(prefix.length());
					}
					if (norm.isEmpty() || norm.contains("..")) continue;
					if (onlySet != null && !onlySet.contains(norm.toLowerCase(Locale.US))) continue;

					final File outFile = new File(destRoot, norm);
					if (!outFile.getCanonicalPath().startsWith(canonicalRoot)) continue;
					File parent = outFile.getParentFile();
					if (parent != null && !parent.exists()) parent.mkdirs();

					final Throwable[] writeErr = new Throwable[1];
					try (BufferedOutputStream bos = new BufferedOutputStream(new FileOutputStream(outFile), 32768)) {
						ExtractOperationResult res = item.extractSlow(new ISequentialOutStream() {
							@Override
							public int write(byte[] data) throws SevenZipException {
								try {
									bos.write(data);
									return data.length;
								} catch (Throwable ioEx) {
									writeErr[0] = ioEx;
									throw new SevenZipException(ioEx);
								}
							}
						});
						bos.flush();
						if (writeErr[0] != null) return "Write error: " + writeErr[0].getMessage();
						if (res != ExtractOperationResult.OK) {
							return "Archive error (" + res.name() + ") — password-protected or corrupted file";
						}
					}
				}
				return "OK";
			} catch (Throwable t) {
				Log.w("UlisegasModImport", "SevenZip extract failed", t);
				if (!archivePath.toLowerCase(Locale.US).endsWith(".zip")) {
					return "Extraction failed: " + t.getMessage();
				}
			}
		}

		// Standard ZipFile fallback
		try (ZipFile zf = new ZipFile(archivePath)) {
			Enumeration<? extends ZipEntry> en = zf.entries();
			byte[] buf = new byte[32768];
			while (en.hasMoreElements()) {
				ZipEntry e = en.nextElement();
				if (e.isDirectory()) continue;
				String norm = normalizeArchiveEntryPath(e.getName());
				if (norm == null || norm.isEmpty() || shouldIgnoreArchivePath(norm)) continue;
				if (!prefix.isEmpty()) {
					if (!norm.startsWith(prefix)) continue;
					norm = norm.substring(prefix.length());
				}
				if (norm.isEmpty() || norm.contains("..")) continue;
				if (onlySet != null && !onlySet.contains(norm.toLowerCase(Locale.US))) continue;

				File outFile = new File(destRoot, norm);
				if (!outFile.getCanonicalPath().startsWith(canonicalRoot)) continue;
				File parent = outFile.getParentFile();
				if (parent != null && !parent.exists()) parent.mkdirs();

				try (InputStream is = zf.getInputStream(e);
					 BufferedOutputStream bos = new BufferedOutputStream(new FileOutputStream(outFile), 32768)) {
					int r;
					while ((r = is.read(buf)) != -1) {
						bos.write(buf, 0, r);
					}
				}
			}
			return "OK";
		} catch (Throwable t) {
			return "Extraction failed: " + t.getMessage();
		}
	}

	public static void deleteImportCacheFile(final String path) {
		if (path == null || path.isEmpty()) return;
		try {
			File f = new File(path);
			if (f.exists()) f.delete();
		} catch (Throwable ignored) {}
	}

	private static String normalizeArchiveEntryPath(String raw) {
		if (raw == null) return null;
		String s = raw.replace('\\', '/').trim();
		while (s.startsWith("./")) s = s.substring(2);
		while (s.startsWith("/")) s = s.substring(1);
		return s;
	}

	private static boolean shouldIgnoreArchivePath(String norm) {
		String lower = norm.toLowerCase(Locale.US);
		return lower.startsWith("__macosx/") || lower.equals("__macosx") || lower.endsWith("/.ds_store") || lower.equals(".ds_store") || lower.endsWith("/thumbs.db");
	}

	private static String escapeJsonError(String s) {
		if (s == null) return "Unknown error";
		return s.replace("\\", "\\\\").replace("\"", "\\\"").replace("\n", " ").replace("\r", "");
	}

	private static boolean hasStoragePermissionInternal(Context ctx) {
		if (Build.VERSION.SDK_INT >= 30) {
			return Environment.isExternalStorageManager();
		}
		if (Build.VERSION.SDK_INT >= 23 && ctx != null) {
			return ctx.checkSelfPermission(Manifest.permission.READ_EXTERNAL_STORAGE) == PackageManager.PERMISSION_GRANTED
				&& ctx.checkSelfPermission(Manifest.permission.WRITE_EXTERNAL_STORAGE) == PackageManager.PERMISSION_GRANTED;
		}
		return true;
	}

	private void updateStorageGrantTransition() {
		boolean nowGranted = hasStoragePermissionInternal(this);
		if (nowGranted && !lastStorageGranted) {
			storagePermissionJustGranted = true;
		}
		lastStorageGranted = nowGranted;
	}

	public static boolean hasStoragePermission() {
		Context ctx = (instance != null) ? instance : appContext;
		return hasStoragePermissionInternal(ctx);
	}

	public static boolean consumeStoragePermissionRefresh() {
		if (storagePermissionJustGranted) {
			storagePermissionJustGranted = false;
			return true;
		}
		return false;
	}

	public static void requestStoragePermission() {
		mainHandler.post(new Runnable() {
			@Override
			public void run() {
				final MainActivity act = instance;
				if (act == null) return;
				if (hasStoragePermissionInternal(act)) return;

				if (Build.VERSION.SDK_INT >= 30) {
					try {
						Intent intent = new Intent(Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION);
						intent.setData(Uri.parse("package:" + act.getPackageName()));
						if (act.getPackageManager().resolveActivity(intent, 0) != null) {
							act.startActivity(intent);
							return;
						}
					} catch (Throwable ignored) {}
					try {
						Intent fallback = new Intent(Settings.ACTION_MANAGE_ALL_FILES_ACCESS_PERMISSION);
						act.startActivity(fallback);
						return;
					} catch (Throwable t) {
						Log.w("UlisegasStorage", "Could not open All Files Access settings", t);
					}
				}

				if (Build.VERSION.SDK_INT >= 23) {
					try {
						act.requestPermissions(new String[] {
							Manifest.permission.READ_EXTERNAL_STORAGE,
							Manifest.permission.WRITE_EXTERNAL_STORAGE
						}, REQ_STORAGE_PERMISSIONS);
					} catch (Throwable t) {
						Log.w("UlisegasStorage", "requestPermissions failed", t);
					}
				}
			}
		});
	}

	private void clearSessionActiveMarkers() {
		try {
			File[] markers = new File[] {
				new File(new File(getFilesDir(), "crash"), "session_active.json"),
				new File(new File(Environment.getExternalStorageDirectory(), ".UlisegasEngine/crash"), "session_active.json")
			};
			for (File f : markers) {
				if (f != null && f.exists()) {
					// Clean exit / finishing activity should not trigger UNCLEAN_EXIT on next boot
					f.delete();
				}
			}
		} catch (Throwable ignored) {}
	}

	@Override
	protected void onStop() {
		activityInForeground = false;
		if (isFinishing()) {
			clearSessionActiveMarkers();
		}
		// Clear & disconnect Discord RPC synchronously when leaving the app so swiping away
		// from Recents (SIGKILL without onDestroy) never leaves stuck Rich Presence in Discord.
		// Preserves last presence when merely backgrounded so onResume() restores it automatically.
		shutdownDiscordRpcInternal(isFinishing());
		super.onStop();
	}

	@Override
	protected void onDestroy() {
		activityInForeground = false;
		clearSessionActiveMarkers();
		// Synchronous shutdown on UI thread so Discord receives clear + disconnect before exit.
		shutdownDiscordRpcInternal(true);
		super.onDestroy();
	}

	private static Intent resolveDiscordServiceIntent(Context ctx) {
		if (ctx == null) return null;
		PackageManager pm = ctx.getPackageManager();
		if (pm == null) return null;
		for (String pkg : DISCORD_PACKAGES) {
			Intent intent = new Intent(DISCORD_RPC_ACTION).setPackage(pkg);
			if (pm.resolveService(intent, 0) != null) {
				return intent;
			}
		}
		return null;
	}

	private static void sendDiscordFrameInternal(String frameJson) {
		if (frameJson == null) return;
		if (!isDiscordConnectionAlive()) {
			shutdownDiscordRpcInternal(false);
			if (hasLastPresence) scheduleDiscordReconnect(1200L);
			return;
		}
		Parcel data = Parcel.obtain();
		Parcel reply = Parcel.obtain();
		try {
			data.writeInterfaceToken(DISCORD_RPC_CONN_DESC);
			data.writeString(frameJson);
			discordConnectionBinder.transact(1, data, reply, 0); // IDiscordRpcConnection.sendFrame(String)
			reply.readException();
		} catch (Throwable t) {
			Log.w(DISCORD_RPC_TAG, "sendFrame failed, reconnecting Discord RPC", t);
			shutdownDiscordRpcInternal(false);
			if (hasLastPresence) scheduleDiscordReconnect(1200L);
		} finally {
			reply.recycle();
			data.recycle();
		}
	}

	private static String httpGetString(String urlStr) {
		HttpURLConnection conn = null;
		try {
			URL url = new URL(urlStr);
			conn = (HttpURLConnection) url.openConnection();
			conn.setRequestMethod("GET");
			conn.setConnectTimeout(4500);
			conn.setReadTimeout(4500);
			conn.setRequestProperty("Accept", "application/json");
			conn.setRequestProperty("User-Agent", "UlisegasEngine-Android/2.21");
			int code = conn.getResponseCode();
			if (code < 200 || code >= 300) return null;
			InputStream is = conn.getInputStream();
			if (is == null) return null;
			BufferedReader br = new BufferedReader(new InputStreamReader(is, StandardCharsets.UTF_8));
			StringBuilder sb = new StringBuilder();
			String line;
			while ((line = br.readLine()) != null) {
				sb.append(line);
			}
			br.close();
			return sb.toString();
		} catch (Throwable ignored) {
			return null;
		} finally {
			if (conn != null) {
				try { conn.disconnect(); } catch (Throwable ignored) {}
			}
		}
	}

	private static void fetchDiscordAppMetadataAsync(final long targetAppId) {
		if (targetAppId <= 0L) return;
		if (discordAppNames.containsKey(targetAppId) && discordAppAssets.containsKey(targetAppId)) return;
		if (discordMetaFetching.putIfAbsent(targetAppId, Boolean.TRUE) != null) return;

		new Thread(new Runnable() {
			@Override
			public void run() {
				boolean gotName = discordAppNames.containsKey(targetAppId);
				boolean changed = false;
				try {
					if (!gotName) {
						String rpcBody = httpGetString("https://discord.com/api/v10/applications/" + targetAppId + "/rpc");
						if (rpcBody != null && !rpcBody.isEmpty()) {
							JSONObject obj = new JSONObject(rpcBody);
							String appName = obj.optString("name", "").trim();
							if (!appName.isEmpty()) {
								discordAppNames.put(targetAppId, appName);
								gotName = true;
								changed = true;
							}
						}
					}

					if (!discordAppAssets.containsKey(targetAppId)) {
						String assetsBody = httpGetString("https://discord.com/api/v10/oauth2/applications/" + targetAppId + "/assets");
						if (assetsBody != null && !assetsBody.isEmpty()) {
							JSONArray arr = new JSONArray(assetsBody);
							HashMap<String, String> assetMap = new HashMap<String, String>();
							for (int i = 0; i < arr.length(); i++) {
								JSONObject item = arr.optJSONObject(i);
								if (item == null) continue;
								String aName = item.optString("name", "").trim().toLowerCase(Locale.ROOT);
								String aId = item.optString("id", "").trim();
								if (!aName.isEmpty() && !aId.isEmpty()) {
									assetMap.put(aName, aId);
								}
							}
							discordAppAssets.put(targetAppId, assetMap);
							if (!assetMap.isEmpty()) changed = true;
						}
					}
				} catch (Throwable t) {
					Log.w(DISCORD_RPC_TAG, "Failed to fetch Discord app metadata for " + targetAppId, t);
				} finally {
					if (!gotName) {
						discordMetaFetching.remove(targetAppId);
					}
				}

				if (changed) {
					mainHandler.post(new Runnable() {
						@Override
						public void run() {
							if (discordAppId == targetAppId && hasLastPresence && discordBound) {
								rebuildAndSendPendingActivity();
							}
						}
					});
				}
			}
		}, "UlisegasDiscordMeta-" + targetAppId).start();
	}

	private static String resolveDiscordAppName(long appId) {
		String cached = discordAppNames.get(appId);
		if (cached != null && !cached.trim().isEmpty()) {
			String clipped = clipPresenceText(cached);
			if (clipped != null) return clipped;
		}
		if (appId != DEFAULT_DISCORD_APP_ID && discordFallbackName != null && !discordFallbackName.trim().isEmpty()) {
			String clipped = clipPresenceText(discordFallbackName);
			if (clipped != null) return clipped;
		}
		return DEFAULT_DISCORD_APP_NAME;
	}

	private static final String DEFAULT_FNF_LOGO_URL = "https://raw.githubusercontent.com/xUsoCarrusoX3/Uli-engine/main/templates/android/res/drawable-xxxhdpi/icon_fnf.png";
	private static final String DEFAULT_ULI_LOGO_URL = "https://raw.githubusercontent.com/xUsoCarrusoX3/Uli-engine/main/art/icons/iconOG.png";

	private static String resolveAssetValue(long appId, String val) {
		HashMap<String, String> map = discordAppAssets.get(appId);
		String s = (val != null) ? val.trim() : "";

		// For the default Uli Engine app, prefer native uploaded Discord Art Assets (`icon_fnf` / `icon_uli` / `icon`)
		// when present in the Developer Portal so Android Discord IPC never drops the icon to `?`.
		if (appId == DEFAULT_DISCORD_APP_ID) {
			boolean wantUli = s.equalsIgnoreCase(DEFAULT_ULI_LOGO_URL) || s.equalsIgnoreCase("icon_uli");
			boolean wantFnf = s.isEmpty() || s.equalsIgnoreCase("icon") || s.equalsIgnoreCase("icon_fnf") || s.equalsIgnoreCase(DEFAULT_FNF_LOGO_URL);
			if (map != null && (wantUli || wantFnf)) {
				String preferredKey = wantUli ? "icon_uli" : "icon_fnf";
				String resolved = map.get(preferredKey);
				if (resolved == null) resolved = map.get("icon");
				if (resolved != null && isSupportedAssetValue(resolved)) return resolved;
			}
			if (s.isEmpty() || s.equalsIgnoreCase("icon")) return DEFAULT_FNF_LOGO_URL;
		}

		if (s.isEmpty()) return null;
		if (isSupportedAssetValue(s)) return s;
		if (map != null) {
			String resolved = map.get(s.toLowerCase(Locale.ROOT));
			if (resolved != null && isSupportedAssetValue(resolved)) return resolved;
		}
		return null;
	}

	private static void rebuildAndSendPendingActivity() {
		if (!hasLastPresence) return;
		try {
			JSONObject activity = new JSONObject();
			activity.put("name", resolveDiscordAppName(discordAppId));
			activity.put("type", 0);

			String cleanDetails = clipPresenceText(lastRpcDetails);
			if (cleanDetails != null) activity.put("details", cleanDetails);

			String cleanState = clipPresenceText(lastRpcState);
			if (cleanState != null) activity.put("state", cleanState);

			if (lastRpcStartSec > 0 || lastRpcEndSec > 0) {
				JSONObject timestamps = new JSONObject();
				if (lastRpcStartSec > 0) timestamps.put("start", ((long) lastRpcStartSec) * 1000L);
				if (lastRpcEndSec > 0) timestamps.put("end", ((long) lastRpcEndSec) * 1000L);
				activity.put("timestamps", timestamps);
			}

			JSONObject assets = new JSONObject();
			String cleanLargeText = clipPresenceText(lastRpcLargeText);
			if (cleanLargeText != null) assets.put("large_text", cleanLargeText);
			String resolvedLarge = resolveAssetValue(discordAppId, lastRpcLargeKey);
			if (resolvedLarge != null) assets.put("large_image", resolvedLarge);
			String resolvedSmall = resolveAssetValue(discordAppId, lastRpcSmallKey);
			if (resolvedSmall != null) assets.put("small_image", resolvedSmall);
			if (assets.length() > 0) {
				activity.put("assets", assets);
			}

			JSONObject args = new JSONObject();
			args.put("pid", android.os.Process.myPid());
			args.put("activity", activity);

			JSONObject frame = new JSONObject();
			frame.put("cmd", "SET_ACTIVITY");
			frame.put("nonce", String.valueOf(discordNonceCounter++));
			frame.put("args", args);

			pendingActivityFrame = frame.toString();
			if (!activityInForeground) return;
			if (!discordBound || !isDiscordConnectionAlive()) {
				connectDiscordRpcInternal(discordAppId, discordFallbackName);
			} else {
				sendDiscordFrameInternal(pendingActivityFrame);
			}
		} catch (Throwable t) {
			Log.w(DISCORD_RPC_TAG, "rebuildAndSendPendingActivity error", t);
		}
	}

	private static void connectDiscordRpcInternal(long parsedId, String fallbackName) {
		discordFallbackName = (fallbackName != null && !fallbackName.trim().isEmpty())
			? fallbackName.trim()
			: DEFAULT_DISCORD_APP_NAME;

		fetchDiscordAppMetadataAsync(parsedId);
		if (!activityInForeground) {
			discordAppId = parsedId;
			return;
		}

		if (discordBound && discordAppId == parsedId && isDiscordConnectionAlive()) {
			if (hasLastPresence) {
				rebuildAndSendPendingActivity();
			}
			return;
		}
		if (discordBound) {
			shutdownDiscordRpcInternal(false);
		}
		discordAppId = parsedId;
		lastDiscordReconnectAtMs = System.currentTimeMillis();
		final Context ctx = (instance != null) ? instance : appContext;
		Intent intent = resolveDiscordServiceIntent(ctx);
		if (intent == null) {
			return;
		}
		try {
			discordBound = ctx.bindService(intent, discordServiceConnection, Context.BIND_AUTO_CREATE);
			if (discordBound && hasLastPresence && isDiscordConnectionAlive()) {
				rebuildAndSendPendingActivity();
			}
		} catch (Throwable t) {
			Log.w(DISCORD_RPC_TAG, "bindService failed", t);
			discordBound = false;
		}
	}

	public static void connectDiscordRpc(final String clientIdStr) {
		connectDiscordRpcWithFallback(clientIdStr, "");
	}

	public static void connectDiscordRpcWithFallback(final String clientIdStr, final String fallbackName) {
		mainHandler.post(new Runnable() {
			@Override
			public void run() {
				long parsedId = DEFAULT_DISCORD_APP_ID;
				if (clientIdStr != null && !clientIdStr.trim().isEmpty()) {
					try {
						parsedId = Long.parseLong(clientIdStr.trim());
					} catch (Throwable ignored) {}
				}
				connectDiscordRpcInternal(parsedId, fallbackName);
			}
		});
	}

	private static boolean isSupportedAssetValue(String val) {
		if (val == null) return false;
		String s = val.trim();
		if (s.isEmpty()) return false;
		if (s.startsWith("https://") || s.startsWith("http://") || s.startsWith("mp:")) return true;
		for (int i = 0; i < s.length(); i++) {
			char c = s.charAt(i);
			if (c < '0' || c > '9') return false;
		}
		return true;
	}

	private static String clipPresenceText(String text) {
		if (text == null) return null;
		String s = text.trim();
		if (s.isEmpty()) return null;
		return (s.length() <= 128) ? s : s.substring(0, 127).trim() + "…";
	}

	public static void updateDiscordRpc(
		final String details,
		final String state,
		final String smallImageKey,
		final String largeImageKey,
		final String largeImageText,
		final int startTimestampSec,
		final int endTimestampSec
	) {
		mainHandler.post(new Runnable() {
			@Override
			public void run() {
				lastRpcDetails = (details != null) ? details : "";
				lastRpcState = (state != null) ? state : "";
				lastRpcSmallKey = (smallImageKey != null) ? smallImageKey : "";
				lastRpcLargeKey = (largeImageKey != null) ? largeImageKey : "";
				lastRpcLargeText = (largeImageText != null) ? largeImageText : "";
				lastRpcStartSec = startTimestampSec;
				lastRpcEndSec = endTimestampSec;
				hasLastPresence = true;
				// Coalesce burst transitions (e.g. Song -> Loading -> Freeplay) so the LATEST state ALWAYS sends!
				if (!discordFlushScheduled) {
					discordFlushScheduled = true;
					mainHandler.postDelayed(discordFlushRunnable, 90L);
				}
			}
		});
	}

	private static void sendClearActivityFrameSync() {
		if (discordConnectionBinder == null || !isDiscordConnectionAlive()) return;
		try {
			JSONObject args = new JSONObject();
			args.put("pid", android.os.Process.myPid());
			args.put("activity", JSONObject.NULL);

			JSONObject frame = new JSONObject();
			frame.put("cmd", "SET_ACTIVITY");
			frame.put("nonce", String.valueOf(discordNonceCounter++));
			frame.put("args", args);

			Parcel data = Parcel.obtain();
			Parcel reply = Parcel.obtain();
			try {
				data.writeInterfaceToken(DISCORD_RPC_CONN_DESC);
				data.writeString(frame.toString());
				discordConnectionBinder.transact(1, data, reply, 0); // IDiscordRpcConnection.sendFrame(String)
				reply.readException();
			} finally {
				reply.recycle();
				data.recycle();
			}
		} catch (Throwable ignored) {}
	}

	private static void shutdownDiscordRpcInternal(boolean clearLastPresence) {
		mainHandler.removeCallbacks(discordReconnectRunnable);
		discordReconnectScheduled = false;
		mainHandler.removeCallbacks(discordFlushRunnable);
		discordFlushScheduled = false;
		if (clearLastPresence) {
			pendingActivityFrame = null;
			hasLastPresence = false;
		}
		discordReady = false;
		if (discordConnectionBinder != null) {
			sendClearActivityFrameSync();
			Parcel data = Parcel.obtain();
			Parcel reply = Parcel.obtain();
			try {
				data.writeInterfaceToken(DISCORD_RPC_CONN_DESC);
				discordConnectionBinder.transact(2, data, reply, 0); // IDiscordRpcConnection.disconnect()
				reply.readException();
			} catch (Throwable ignored) {
			} finally {
				reply.recycle();
				data.recycle();
			}
			discordConnectionBinder = null;
		}
		if (discordBound) {
			final Context ctx = (instance != null) ? instance : appContext;
			if (ctx != null) {
				try {
					ctx.unbindService(discordServiceConnection);
				} catch (Throwable ignored) {}
			}
			discordBound = false;
		}
	}

	public static void shutdownDiscordRpc() {
		mainHandler.post(new Runnable() {
			@Override
			public void run() {
				shutdownDiscordRpcInternal(true);
			}
		});
	}

	public static void initNativeCrash(final String crashDir) {
		try {
			Context ctx = (instance != null) ? instance : appContext;
			String internalDir = "";
			if (ctx != null) {
				File f = new File(ctx.getFilesDir(), "crash");
				if (!f.exists()) f.mkdirs();
				internalDir = f.getAbsolutePath() + "/";
			}
			nativeCrashInit(crashDir, internalDir);
		} catch (Throwable t) {
			Log.e("UlisegasCrash", "nativeCrashInit error", t);
		}
	}

	private static void clearPendingCrashBreadcrumbs() {
		try {
			Context ctx = (instance != null) ? instance : appContext;
			if (ctx != null) {
				File fInt = new File(new File(ctx.getFilesDir(), "crash"), ".pending_crash.txt");
				if (fInt.exists()) fInt.delete();
			}
		} catch (Throwable ignored) {}
		try {
			File fExt = new File(new File(Environment.getExternalStorageDirectory(), ".UlisegasEngine/crash"), ".pending_crash.txt");
			if (fExt.exists()) fExt.delete();
		} catch (Throwable ignored) {}
	}

	private void checkAndShowPendingCrashReport() {
		try {
			File[] candidates = new File[] {
				new File(new File(getFilesDir(), "crash"), ".pending_crash.txt"),
				new File(new File(Environment.getExternalStorageDirectory(), ".UlisegasEngine/crash"), ".pending_crash.txt")
			};
			for (File cand : candidates) {
				if (cand != null && cand.isFile() && cand.length() > 0) {
					StringBuilder sb = new StringBuilder();
					try (BufferedReader br = new BufferedReader(new InputStreamReader(new java.io.FileInputStream(cand), StandardCharsets.UTF_8))) {
						String line;
						while ((line = br.readLine()) != null) {
							sb.append(line).append('\n');
						}
					}
					String report = sb.toString().trim();
					String pathHint = cand.getParent() != null ? cand.getParent() : cand.getAbsolutePath();
					clearPendingCrashBreadcrumbs();
					if (!report.isEmpty()) {
						final String finalReport = "Recovered from previous unexpected crash:\n\n" + report;
						final String finalPath = pathHint;
						mainHandler.postDelayed(new Runnable() {
							@Override
							public void run() {
								launchCrashHandler("Recovered Crash Report", finalReport, finalPath);
							}
						}, 350L);
						return;
					}
				}
			}
		} catch (Throwable t) {
			Log.w("UlisegasCrash", "checkAndShowPendingCrashReport failed", t);
		}
	}

	private static void installJavaCrashHandler() {
		final Thread.UncaughtExceptionHandler previous = Thread.getDefaultUncaughtExceptionHandler();
		Thread.setDefaultUncaughtExceptionHandler(new Thread.UncaughtExceptionHandler() {
			@Override
			public void uncaughtException(Thread t, Throwable e) {
				if (!crashLaunched) {
					try {
						StringWriter sw = new StringWriter();
						PrintWriter pw = new PrintWriter(sw);
						pw.println("Java Uncaught Exception on thread: " + (t != null ? t.getName() : "unknown"));
						if (e != null) e.printStackTrace(pw);
						pw.flush();
						String errLog = sw.toString();
						String path = writeFallbackCrashFile(errLog);
						launchCrashHandler("Uli Engine - Java Crash", errLog, path);
						Thread.sleep(350);
					} catch (Throwable ignored) {}
				}
				if (previous != null) {
					try { previous.uncaughtException(t, e); } catch (Throwable ignored) {}
				}
				android.os.Process.killProcess(android.os.Process.myPid());
				System.exit(1);
			}
		});
	}

	private static String writeFallbackCrashFile(String errLog) {
		String savedPath = "";
		String ts = new SimpleDateFormat("yyyy-MM-dd_HH-mm-ss", Locale.US).format(new Date());
		byte[] bytes = (errLog != null ? errLog : "").getBytes(StandardCharsets.UTF_8);
		try {
			Context ctx = (instance != null) ? instance : appContext;
			if (ctx != null) {
				File intDir = new File(ctx.getFilesDir(), "crash");
				if (!intDir.exists()) intDir.mkdirs();
				File intOut = new File(intDir, "UlisegasEngine_java_" + ts + ".txt");
				try (FileOutputStream fos = new FileOutputStream(intOut)) { fos.write(bytes); }
				File intPend = new File(intDir, ".pending_crash.txt");
				try (FileOutputStream fos = new FileOutputStream(intPend)) { fos.write(bytes); }
				savedPath = intOut.getAbsolutePath();
			}
		} catch (Throwable ignored) {}
		try {
			File dir = new File(Environment.getExternalStorageDirectory(), ".UlisegasEngine/crash");
			if (!dir.exists()) dir.mkdirs();
			File out = new File(dir, "UlisegasEngine_java_" + ts + ".txt");
			try (FileOutputStream fos = new FileOutputStream(out)) { fos.write(bytes); }
			File extPend = new File(dir, ".pending_crash.txt");
			try (FileOutputStream fos = new FileOutputStream(extPend)) { fos.write(bytes); }
			savedPath = out.getAbsolutePath();
		} catch (Throwable ignored) {}
		return savedPath;
	}

	private static volatile String connectedServerUrl = "";

	public static void setConnectedServerUrl(final String url) {
		if (url == null) return;
		final String clean = url.trim();
		if (clean.isEmpty()) return;
		connectedServerUrl = clean;
		final Context ctx = (instance != null) ? instance : appContext;
		if (ctx != null) {
			try {
				ctx.getSharedPreferences("uli_online_cfg", Context.MODE_PRIVATE)
					.edit()
					.putString("connected_server_url", clean)
					.apply();
			} catch (Throwable ignored) {}
		}
	}

	public static void launchCrashHandler(final String title, final String errorLog, final String dumpPath) {
		crashLaunched = true;
		final Context ctx = (instance != null) ? instance : appContext;
		if (ctx == null) return;
		try {
			Intent intent = new Intent(ctx, MiuixCrashActivity.class);
			intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_MULTIPLE_TASK | Intent.FLAG_ACTIVITY_NO_ANIMATION);
			intent.putExtra(MiuixCrashActivity.EXTRA_TITLE, title);
			intent.putExtra(MiuixCrashActivity.EXTRA_ERROR, errorLog);
			intent.putExtra(MiuixCrashActivity.EXTRA_PATH, dumpPath);
			String srvUrl = connectedServerUrl;
			if (srvUrl == null || srvUrl.isEmpty()) {
				try {
					srvUrl = ctx.getSharedPreferences("uli_online_cfg", Context.MODE_PRIVATE)
						.getString("connected_server_url", "");
				} catch (Throwable ignored) {}
			}
			if (srvUrl != null && !srvUrl.isEmpty()) {
				intent.putExtra(MiuixCrashActivity.EXTRA_SERVER_URL, srvUrl);
			}
			ctx.startActivity(intent);
			clearPendingCrashBreadcrumbs();
		} catch (Throwable t) {
			Log.e("UlisegasCrash", "launchCrashHandler failed", t);
		}
	}

	@SuppressWarnings("deprecation")
	public static void triggerVibration(final int durationMs, final int amplitude) {
		final Context ctx = (instance != null) ? instance : appContext;
		if (ctx == null || durationMs <= 0) return;
		try {
			Vibrator vib = null;
			if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
				VibratorManager vm = (VibratorManager) ctx.getSystemService(Context.VIBRATOR_MANAGER_SERVICE);
				if (vm != null) vib = vm.getDefaultVibrator();
			} else {
				vib = (Vibrator) ctx.getSystemService(Context.VIBRATOR_SERVICE);
			}
			if (vib == null || !vib.hasVibrator()) return;
			if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
				int amp = Math.max(1, Math.min(255, amplitude));
				vib.vibrate(VibrationEffect.createOneShot(durationMs, amp));
			} else {
				vib.vibrate(durationMs);
			}
		} catch (Throwable ignored) {}
	}

	private static String formatUpdateBytes(long bytes) {
		if (bytes <= 0L) return "0 B";
		if (bytes < 1024L) return bytes + " B";
		if (bytes < 1024L * 1024L) return String.format(Locale.US, "%.1f KB", bytes / 1024.0);
		return String.format(Locale.US, "%.2f MB", bytes / (1024.0 * 1024.0));
	}

	public static void cancelAndroidSelfUpdate() {
		synchronized (updateLock) {
			updateCancelled = true;
		}
	}

	public static String getAndroidUpdateStatusJson() {
		try {
			JSONObject obj = new JSONObject();
			synchronized (updateLock) {
				obj.put("active", updateActive);
				obj.put("phase", updatePhase != null ? updatePhase : "idle");
				obj.put("statusText", updateStatusText != null ? updateStatusText : "");
				obj.put("percent", updatePercent);
				obj.put("bytesDone", updateBytesDone);
				obj.put("totalBytes", updateTotalBytes);
				obj.put("speedBps", updateSpeedBps);
				obj.put("error", updateError != null ? updateError : "");
			}
			return obj.toString();
		} catch (Throwable ignored) {
			return "{\"active\":false,\"phase\":\"idle\"}";
		}
	}

	public static void startAndroidSelfUpdate(final String apkUrl) {
		if (apkUrl == null || !apkUrl.startsWith("https://")) {
			synchronized (updateLock) {
				updateActive = false;
				updatePhase = "error";
				updateStatusText = "Invalid update URL.";
				updateError = "Invalid HTTPS APK URL.";
			}
			return;
		}
		final Context ctx = (instance != null) ? instance : appContext;
		if (ctx == null) return;

		synchronized (updateLock) {
			if (updateActive) return;
			updateActive = true;
			updateCancelled = false;
			updatePhase = "downloading";
			updateStatusText = "Connecting to GitHub...";
			updateError = "";
			updatePercent = 0;
			updateBytesDone = 0L;
			updateTotalBytes = 0L;
			updateSpeedBps = 0.0;
			waitingInstallPermission = false;
		}

		new Thread(new Runnable() {
			@Override
			public void run() {
				final int BUF_SZ = 262144;
				final int PART_COUNT = 4;
				File metaFile = null;
				File tmpFile = null;
				File[] partFiles = null;
				boolean deletePartsOnExit = false;
				try {
					File updatesDir = new File(ctx.getCacheDir(), "updates");
					if (!updatesDir.exists()) updatesDir.mkdirs();

					metaFile = new File(updatesDir, "ulisegas_update.meta");
					tmpFile = new File(updatesDir, "ulisegas_update.apk.part");
					File finalApk = new File(updatesDir, "ulisegas_update.apk");
					if (finalApk.exists()) try { finalApk.delete(); } catch (Throwable ignored) {}

					String curUrl = resolveHttpsRedirects(apkUrl, 8);
					long[] probe = probeRangeSupport(curUrl);
					long totalLen = probe[0];
					boolean supportsRange = (probe[1] == 1L);
					if (totalLen < 0L) totalLen = 0L;

					synchronized (updateLock) {
						updateTotalBytes = totalLen;
					}

					String expectedMeta = apkUrl + "\n" + totalLen;
					boolean metaMatch = false;
					if (metaFile.isFile()) {
						try {
							String prevMeta = readUtf8Small(metaFile);
							metaMatch = expectedMeta.equals(prevMeta);
						} catch (Throwable ignored) {}
					}
					if (!metaMatch) {
						File[] oldFiles = updatesDir.listFiles();
						if (oldFiles != null) {
							for (File f : oldFiles) {
								if (!f.equals(metaFile)) {
									try { f.delete(); } catch (Throwable ignored) {}
								}
							}
						}
						writeUtf8Small(metaFile, expectedMeta);
					}

					final long[] lastSampleMs = { System.currentTimeMillis() };
					final long[] lastSampleBytes = { 0L };
					final double[] emaSpeed = { 0.0 };
					final java.util.concurrent.atomic.AtomicLong doneAtomic = new java.util.concurrent.atomic.AtomicLong(0L);
					final long totalFinal = totalLen;
					final boolean useParallel = supportsRange && totalLen >= 4L * 1024L * 1024L;
					if (useParallel) {
						partFiles = new File[PART_COUNT];
						long chunkSize = (totalLen + PART_COUNT - 1L) / PART_COUNT;
						final long[] starts = new long[PART_COUNT];
						final long[] ends = new long[PART_COUNT];
						long initialDone = 0L;
						for (int i = 0; i < PART_COUNT; i++) {
							long s = i * chunkSize;
							long e = Math.min(totalLen - 1L, s + chunkSize - 1L);
							starts[i] = s;
							ends[i] = e;
							partFiles[i] = new File(updatesDir, "ulisegas_update.apk.part" + i);
							long wantLen = Math.max(0L, e - s + 1L);
							if (partFiles[i].isFile()) {
								long curLen = partFiles[i].length();
								if (curLen > wantLen) {
									try { partFiles[i].delete(); } catch (Throwable ignored) {}
								} else {
									initialDone += curLen;
								}
							}
						}
						doneAtomic.set(initialDone);
						lastSampleBytes[0] = initialDone;

						final java.util.concurrent.atomic.AtomicReference<Throwable> firstErr = new java.util.concurrent.atomic.AtomicReference<Throwable>(null);
						final String resolvedUrl = curUrl;
						final File[] partsRef = partFiles;
						Thread[] workers = new Thread[PART_COUNT];
						for (int i = 0; i < PART_COUNT; i++) {
							final int idx = i;
							final long cStart = starts[i];
							final long cEnd = ends[i];
							final long cNeed = Math.max(0L, cEnd - cStart + 1L);
							final File pf = partsRef[i];
							if (cNeed <= 0L) continue;
							workers[i] = new Thread(new Runnable() {
								@Override
								public void run() {
									for (int attempt = 0; attempt < 3; attempt++) {
										if (updateCancelled || firstErr.get() != null) return;
										long have = pf.isFile() ? pf.length() : 0L;
										if (have >= cNeed) return;
										HttpURLConnection wc = null;
										InputStream is = null;
										BufferedOutputStream bos = null;
										try {
											long rangeFrom = cStart + have;
											wc = openHttpsFollow(resolvedUrl, 8, "bytes=" + rangeFrom + "-" + cEnd);
											int wcode = wc.getResponseCode();
											if (wcode != 206) {
												if (wcode == 200 && rangeFrom == 0L) {
													have = 0L;
												} else {
													throw new RuntimeException("HTTP " + wcode + " on part " + idx);
												}
											}
											is = wc.getInputStream();
											bos = new BufferedOutputStream(new FileOutputStream(pf, have > 0L), BUF_SZ);
											byte[] buf = new byte[BUF_SZ];
											long rem = cNeed - have;
											while (rem > 0L) {
												if (updateCancelled) throw new InterruptedException("cancelled");
												if (firstErr.get() != null) return;
												int toRead = (int) Math.min(buf.length, rem);
												int r = is.read(buf, 0, toRead);
												if (r == -1) break;
												if (r == 0) continue;
												bos.write(buf, 0, r);
												rem -= r;
												long totalNow = doneAtomic.addAndGet(r);
												emitUpdateProgress(totalNow, totalFinal, lastSampleMs, lastSampleBytes, emaSpeed);
											}
											bos.flush();
											if (pf.length() >= cNeed) return;
											throw new RuntimeException("Part " + idx + " ended early");
										} catch (InterruptedException ie) {
											firstErr.compareAndSet(null, ie);
											return;
										} catch (Throwable t) {
											if (attempt == 2) {
												firstErr.compareAndSet(null, t);
												return;
											}
											try { Thread.sleep(450L * (attempt + 1)); } catch (InterruptedException ignored) { return; }
										} finally {
											if (bos != null) try { bos.close(); } catch (Throwable ignored) {}
											if (is != null) try { is.close(); } catch (Throwable ignored) {}
											if (wc != null) try { wc.disconnect(); } catch (Throwable ignored) {}
										}
									}
								}
							}, "UliUpdPart" + i);
							workers[i].setDaemon(true);
							workers[i].start();
						}
						for (Thread w : workers) {
							if (w != null) w.join();
						}
						if (updateCancelled) throw new InterruptedException("cancelled");
						Throwable err = firstErr.get();
						if (err != null) throw err;

						// Concatenate parts into finalApk using 256 KB buffer
						synchronized (updateLock) {
							updatePercent = 99;
							updateStatusText = "Verifying update package...";
						}
						BufferedOutputStream mergeOut = null;
						try {
							mergeOut = new BufferedOutputStream(new FileOutputStream(finalApk, false), BUF_SZ);
							byte[] mbuf = new byte[BUF_SZ];
							for (File pf : partsRef) {
								if (updateCancelled) throw new InterruptedException("cancelled");
								java.io.FileInputStream fis = null;
								try {
									fis = new java.io.FileInputStream(pf);
									int r;
									while ((r = fis.read(mbuf)) != -1) {
										if (updateCancelled) throw new InterruptedException("cancelled");
										mergeOut.write(mbuf, 0, r);
									}
								} finally {
									if (fis != null) try { fis.close(); } catch (Throwable ignored) {}
								}
							}
							mergeOut.flush();
						} finally {
							if (mergeOut != null) try { mergeOut.close(); } catch (Throwable ignored) {}
						}
						long finalLen = finalApk.length();
						if (totalLen > 0L && finalLen != totalLen) {
							throw new RuntimeException("Incomplete APK merge (" + finalLen + "/" + totalLen + ")");
						}
						deletePartsOnExit = true;
					} else {
						// Single-stream fallback with 256 KB buffer + resume support
						long have = (supportsRange && tmpFile.isFile()) ? tmpFile.length() : 0L;
						if (totalLen > 0L && have > totalLen) have = 0L;
						lastSampleBytes[0] = have;
						HttpURLConnection conn = null;
						InputStream is = null;
						BufferedOutputStream bos = null;
						try {
							String rangeHdr = (supportsRange && have > 0L) ? ("bytes=" + have + "-") : null;
							conn = openHttpsFollow(curUrl, 8, rangeHdr);
							int code = conn.getResponseCode();
							if (code == 200 && have > 0L) {
								have = 0L;
								lastSampleBytes[0] = 0L;
							} else if (code < 200 || code >= 300) {
								throw new RuntimeException("HTTP " + code);
							}
							if (totalLen <= 0L) {
								long cl = (Build.VERSION.SDK_INT >= 24) ? conn.getContentLengthLong() : (long) conn.getContentLength();
								if (cl > 0L) {
									totalLen = have + cl;
									synchronized (updateLock) { updateTotalBytes = totalLen; }
								}
							}
							is = conn.getInputStream();
							bos = new BufferedOutputStream(new FileOutputStream(tmpFile, have > 0L), BUF_SZ);
							byte[] buf = new byte[BUF_SZ];
							long received = have;
							int read;
							while ((read = is.read(buf)) != -1) {
								if (updateCancelled) throw new InterruptedException("cancelled");
								bos.write(buf, 0, read);
								received += read;
								emitUpdateProgress(received, totalLen, lastSampleMs, lastSampleBytes, emaSpeed);
							}
							bos.flush();
							if (received < 1024L * 512L) {
								throw new RuntimeException("Downloaded APK is incomplete (" + formatUpdateBytes(received) + ")");
							}
						} finally {
							if (bos != null) try { bos.close(); } catch (Throwable ignored) {}
							if (is != null) try { is.close(); } catch (Throwable ignored) {}
							if (conn != null) try { conn.disconnect(); } catch (Throwable ignored) {}
						}
						if (finalApk.exists()) finalApk.delete();
						if (!tmpFile.renameTo(finalApk)) {
							throw new RuntimeException("Could not finalize downloaded APK file");
						}
						deletePartsOnExit = true;
					}

					if (partFiles != null) {
						for (File pf : partFiles) {
							if (pf != null && pf.exists()) try { pf.delete(); } catch (Throwable ignored) {}
						}
					}
					if (tmpFile != null && tmpFile.exists()) try { tmpFile.delete(); } catch (Throwable ignored) {}
					if (metaFile != null && metaFile.exists()) try { metaFile.delete(); } catch (Throwable ignored) {}
					pendingUpdateApkFile = finalApk;

					synchronized (updateLock) {
						updatePercent = 100;
						updatePhase = "installing";
						updateStatusText = "Preparing update installation...";
					}
					if (!tryRootSilentInstallApk(finalApk)) {
						synchronized (updateLock) {
							updatePercent = 100;
							updatePhase = "installing";
							updateStatusText = "Opening Android installer (mods & saves are preserved)...";
						}
						launchApkInstaller(finalApk);
					}
				} catch (InterruptedException ie) {
					deletePartsOnExit = true;
					synchronized (updateLock) {
						updateActive = false;
						updatePhase = "cancelled";
						updateStatusText = "Update cancelled.";
						updateError = "";
					}
				} catch (Throwable t) {
					synchronized (updateLock) {
						updateActive = false;
						updatePhase = "error";
						updateStatusText = "Download failed.";
						updateError = (t.getMessage() != null && !t.getMessage().isEmpty()) ? t.getMessage() : t.toString();
					}
				} finally {
					if (deletePartsOnExit) {
						if (partFiles != null) {
							for (File pf : partFiles) {
								if (pf != null && pf.exists()) try { pf.delete(); } catch (Throwable ignored) {}
							}
						}
						if (tmpFile != null && tmpFile.exists()) try { tmpFile.delete(); } catch (Throwable ignored) {}
						if (metaFile != null && metaFile.exists()) try { metaFile.delete(); } catch (Throwable ignored) {}
					}
				}
			}
		}, "UlisegasAndroidUpdater").start();
	}

	private static String resolveHttpsRedirects(String startUrl, int maxRedirects) throws Exception {
		String curUrl = startUrl;
		for (int i = 0; i <= maxRedirects; i++) {
			if (updateCancelled) throw new InterruptedException("cancelled");
			if (!curUrl.startsWith("https://")) throw new RuntimeException("Blocked non-HTTPS update URL");
			HttpURLConnection c = null;
			try {
				URL u = new URL(curUrl);
				c = (HttpURLConnection) u.openConnection();
				c.setInstanceFollowRedirects(false);
				c.setConnectTimeout(15000);
				c.setReadTimeout(15000);
				c.setRequestMethod("HEAD");
				c.setRequestProperty("User-Agent", "UlisegasEngine-Android/2.3");
				int code = c.getResponseCode();
				if (code == 301 || code == 302 || code == 303 || code == 307 || code == 308) {
					String loc = c.getHeaderField("Location");
					if (loc == null || loc.isEmpty()) throw new RuntimeException("Redirect missing Location");
					curUrl = new URL(u, loc).toString();
					continue;
				}
				return curUrl;
			} finally {
				if (c != null) try { c.disconnect(); } catch (Throwable ignored) {}
			}
		}
		throw new RuntimeException("Too many redirects");
	}

	private static HttpURLConnection openHttpsFollow(String startUrl, int maxRedirects, String rangeHeader) throws Exception {
		String curUrl = startUrl;
		for (int i = 0; i <= maxRedirects; i++) {
			if (updateCancelled) throw new InterruptedException("cancelled");
			if (!curUrl.startsWith("https://")) throw new RuntimeException("Blocked non-HTTPS update URL");
			URL u = new URL(curUrl);
			HttpURLConnection c = (HttpURLConnection) u.openConnection();
			c.setInstanceFollowRedirects(false);
			c.setConnectTimeout(15000);
			c.setReadTimeout(25000);
			c.setRequestProperty("User-Agent", "UlisegasEngine-Android/2.3");
			if (rangeHeader != null && !rangeHeader.isEmpty()) {
				c.setRequestProperty("Range", rangeHeader);
			}
			int code = c.getResponseCode();
			if (code == 301 || code == 302 || code == 303 || code == 307 || code == 308) {
				String loc = c.getHeaderField("Location");
				c.disconnect();
				if (loc == null || loc.isEmpty()) throw new RuntimeException("Redirect missing Location");
				curUrl = new URL(u, loc).toString();
				continue;
			}
			return c;
		}
		throw new RuntimeException("Too many redirects");
	}

	private static long[] probeRangeSupport(String startUrl) {
		String curUrl = startUrl;
		for (int i = 0; i <= 8; i++) {
			HttpURLConnection c = null;
			try {
				if (!curUrl.startsWith("https://")) return new long[] { 0L, 0L };
				URL u = new URL(curUrl);
				c = (HttpURLConnection) u.openConnection();
				c.setInstanceFollowRedirects(false);
				c.setConnectTimeout(15000);
				c.setReadTimeout(15000);
				c.setRequestProperty("User-Agent", "UlisegasEngine-Android/2.3");
				c.setRequestProperty("Range", "bytes=0-0");
				int code = c.getResponseCode();
				if (code == 301 || code == 302 || code == 303 || code == 307 || code == 308) {
					String loc = c.getHeaderField("Location");
					c.disconnect();
					c = null;
					if (loc == null || loc.isEmpty()) return new long[] { 0L, 0L };
					curUrl = new URL(u, loc).toString();
					continue;
				}
				if (code == 206) {
					String cr = c.getHeaderField("Content-Range");
					if (cr != null) {
						int slash = cr.lastIndexOf('/');
						if (slash >= 0) {
							long tot = Long.parseLong(cr.substring(slash + 1).trim());
							if (tot > 0L) return new long[] { tot, 1L };
						}
					}
				}
				long cl = (Build.VERSION.SDK_INT >= 24) ? c.getContentLengthLong() : (long) c.getContentLength();
				return new long[] { cl > 0L ? cl : 0L, 0L };
			} catch (Throwable ignored) {
				return new long[] { 0L, 0L };
			} finally {
				if (c != null) try { c.disconnect(); } catch (Throwable ignored) {}
			}
		}
		return new long[] { 0L, 0L };
	}

	private static void emitUpdateProgress(long done, long total, long[] lastMs, long[] lastBytes, double[] emaSpeed) {
		long now = System.currentTimeMillis();
		long dtMs;
		long prevB;
		synchronized (updateLock) {
			dtMs = now - lastMs[0];
			if (dtMs < 150L && (total <= 0L || done < total)) return;
			prevB = lastBytes[0];
			lastMs[0] = now;
			lastBytes[0] = done;
			double inst = (dtMs > 0L) ? ((Math.max(0L, done - prevB) * 1000.0) / dtMs) : 0.0;
			emaSpeed[0] = (emaSpeed[0] <= 1.0) ? inst : (inst * 0.35 + emaSpeed[0] * 0.65);
			double spd = emaSpeed[0];
			int pct = (total > 0L) ? (int) Math.min(99L, Math.round((done * 100.0) / total)) : 0;
			updateBytesDone = done;
			updateSpeedBps = spd;
			updatePercent = pct;
			updateStatusText = "Downloading APK " + pct + "% • " + formatUpdateBytes(done)
				+ (total > 0L ? (" / " + formatUpdateBytes(total)) : "")
				+ " • " + formatUpdateBytes((long) spd) + "/s";
		}
	}

	private static String readUtf8Small(File f) throws Exception {
		java.io.FileInputStream fis = null;
		try {
			fis = new java.io.FileInputStream(f);
			byte[] b = new byte[(int) Math.min(4096L, f.length())];
			int n = fis.read(b);
			return n > 0 ? new String(b, 0, n, "UTF-8") : "";
		} finally {
			if (fis != null) try { fis.close(); } catch (Throwable ignored) {}
		}
	}

	private static void writeUtf8Small(File f, String s) throws Exception {
		FileOutputStream fos = null;
		try {
			fos = new FileOutputStream(f, false);
			fos.write(s.getBytes("UTF-8"));
			fos.flush();
		} finally {
			if (fos != null) try { fos.close(); } catch (Throwable ignored) {}
		}
	}

	private static boolean tryRootSilentInstallApk(final File apkFile) {
		if (apkFile == null || !apkFile.isFile()) return false;
		final Context ctx = (instance != null) ? instance : appContext;
		if (ctx == null) return false;
		final String pkgName = ctx.getPackageName();
		final String tmpApk = "/data/local/tmp/ulisegas_update.apk";
		Process checkProc = null;
		try {
			checkProc = new ProcessBuilder("su", "-c", "id").redirectErrorStream(true).start();
			BufferedReader br = new BufferedReader(new InputStreamReader(checkProc.getInputStream()));
			StringBuilder idOut = new StringBuilder();
			String line;
			while ((line = br.readLine()) != null) {
				idOut.append(line);
			}
			int idCode = checkProc.waitFor();
			if (idCode != 0 || !idOut.toString().contains("uid=0")) {
				return false;
			}
		} catch (Throwable ignored) {
			return false;
		} finally {
			if (checkProc != null) {
				try { checkProc.destroy(); } catch (Throwable ignored) {}
			}
		}

		synchronized (updateLock) {
			updatePercent = 100;
			updatePhase = "installing";
			updateStatusText = "Installing update directly (mods & saves are preserved)...";
		}

		Process installProc = null;
		try {
			String srcPath = apkFile.getAbsolutePath().replace("\"", "\\\"");
			String cmd = "cp \"" + srcPath + "\" " + tmpApk
				+ " && chmod 644 " + tmpApk
				+ " && (nohup sh -c 'sleep 2; am start -n " + pkgName + "/com.ulisegas.ulisegasengine.MainActivity >/dev/null 2>&1 || monkey -p " + pkgName + " -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1' >/dev/null 2>&1 &)"
				+ " && pm install -r -d " + tmpApk
				+ "; RET=$?; rm -f " + tmpApk + "; exit $RET";
			installProc = new ProcessBuilder("su", "-c", cmd).redirectErrorStream(true).start();
			BufferedReader br = new BufferedReader(new InputStreamReader(installProc.getInputStream()));
			StringBuilder out = new StringBuilder();
			String line;
			while ((line = br.readLine()) != null) {
				out.append(line).append('\n');
			}
			int code = installProc.waitFor();
			String resStr = out.toString();
			if (code == 0 || resStr.contains("Success")) {
				synchronized (updateLock) {
					updateActive = false;
					updatePhase = "done";
					updateStatusText = "Update installed! Restarting Uli Engine...";
				}
				return true;
			}
		} catch (Throwable ignored) {
		} finally {
			if (installProc != null) {
				try { installProc.destroy(); } catch (Throwable ignored) {}
			}
		}
		return false;
	}

	private static void launchApkInstaller(final File apkFile) {
		mainHandler.post(new Runnable() {
			@Override
			public void run() {
				final Context ctx = (instance != null) ? instance : appContext;
				if (ctx == null || apkFile == null || !apkFile.isFile()) return;
				try {
					if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && !ctx.getPackageManager().canRequestPackageInstalls()) {
						waitingInstallPermission = true;
						synchronized (updateLock) {
							updateActive = false;
							updatePhase = "done";
							updateStatusText = "Allow 'Install unknown apps' in Settings — installer will open automatically when you return!";
						}
						Intent permIntent = new Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES);
						permIntent.setData(Uri.parse("package:" + ctx.getPackageName()));
						permIntent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
						ctx.startActivity(permIntent);
						return;
					}

					Uri contentUri = UpdateFileProvider.getUriForApk(ctx, apkFile);
					Intent installIntent = new Intent(Intent.ACTION_VIEW);
					installIntent.setDataAndType(contentUri, "application/vnd.android.package-archive");
					installIntent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_GRANT_READ_URI_PERMISSION);
					ctx.startActivity(installIntent);

					synchronized (updateLock) {
						updateActive = false;
						updatePhase = "done";
						updateStatusText = "Android installer opened! Tap Update to finish.";
					}
				} catch (Throwable t) {
					synchronized (updateLock) {
						updateActive = false;
						updatePhase = "error";
						updateStatusText = "Could not open installer.";
						updateError = t.getMessage() != null ? t.getMessage() : t.toString();
					}
				}
			}
		});
	}

	/**
	 * Enumerates active local IPv4 interfaces (prioritizing Mobile Hotspot AP & Wi-Fi)
	 * as a JSON array of {"ip","broadcast","iface","priority"} objects for offline LAN mode.
	 */
	public static String getLocalLanInterfacesJson() {
		JSONArray arr = new JSONArray();
		try {
			java.util.List<JSONObject> entries = new java.util.ArrayList<JSONObject>();
			Enumeration<NetworkInterface> ifaces = NetworkInterface.getNetworkInterfaces();
			while (ifaces != null && ifaces.hasMoreElements()) {
				NetworkInterface ni = ifaces.nextElement();
				if (ni == null) continue;
				try {
					if (!ni.isUp() || ni.isLoopback()) continue;
				} catch (Throwable ignored) {
					continue;
				}
				String name = ni.getName() != null ? ni.getName().toLowerCase(Locale.US) : "";
				int prio = 40;
				if (name.startsWith("ap") || name.startsWith("swlan") || name.startsWith("softap") || name.startsWith("wlan1") || name.contains("tether")) {
					prio = 100;
				} else if (name.startsWith("wlan") || name.contains("wifi")) {
					prio = 85;
				} else if (name.startsWith("eth") || name.startsWith("rndis") || name.startsWith("usb")) {
					prio = 65;
				} else if (name.startsWith("rmnet") || name.startsWith("ccmni") || name.startsWith("pdp") || name.startsWith("tun") || name.startsWith("ppp") || name.startsWith("dummy") || name.startsWith("lo")) {
					prio = 5;
				}
				if (prio <= 5) continue;

				for (InterfaceAddress ia : ni.getInterfaceAddresses()) {
					if (ia == null) continue;
					InetAddress addr = ia.getAddress();
					if (!(addr instanceof Inet4Address)) continue;
					if (addr.isLoopbackAddress() || addr.isLinkLocalAddress()) continue;
					String ip = addr.getHostAddress();
					if (ip == null || ip.startsWith("127.") || ip.startsWith("169.254.") || ip.startsWith("0.")) continue;

					String bcast = "";
					InetAddress bAddr = ia.getBroadcast();
					if (bAddr instanceof Inet4Address) {
						bcast = bAddr.getHostAddress();
					} else {
						byte[] raw = addr.getAddress();
						int prefix = ia.getNetworkPrefixLength();
						if (prefix <= 0 || prefix > 32) prefix = 24;
						int ipInt = ((raw[0] & 0xFF) << 24) | ((raw[1] & 0xFF) << 16) | ((raw[2] & 0xFF) << 8) | (raw[3] & 0xFF);
						int mask = (prefix == 0) ? 0 : (0xFFFFFFFF << (32 - prefix));
						int bInt = ipInt | (~mask);
						bcast = ((bInt >>> 24) & 0xFF) + "." + ((bInt >>> 16) & 0xFF) + "." + ((bInt >>> 8) & 0xFF) + "." + (bInt & 0xFF);
					}

					int effPrio = prio;
					if (ip.startsWith("192.168.43.") || ip.startsWith("192.168.137.") || ip.startsWith("192.168.49.")) {
						effPrio += 10;
					}
					JSONObject obj = new JSONObject();
					obj.put("ip", ip);
					obj.put("broadcast", bcast);
					obj.put("iface", name);
					obj.put("priority", effPrio);
					entries.add(obj);
				}
			}
			java.util.Collections.sort(entries, new java.util.Comparator<JSONObject>() {
				@Override
				public int compare(JSONObject a, JSONObject b) {
					return Integer.compare(b.optInt("priority", 0), a.optInt("priority", 0));
				}
			});
			for (JSONObject o : entries) {
				arr.put(o);
			}
		} catch (Throwable ignored) {}
		return arr.toString();
	}

	/**
	 * Returns total physical device RAM in megabytes (MB) for adaptive low-RAM texture/thread budgeting.
	 */
	public static int getTotalRamMb() {
		try {
			Context ctx = (appContext != null) ? appContext : instance;
			if (ctx == null) return 0;
			ActivityManager am = (ActivityManager) ctx.getSystemService(Context.ACTIVITY_SERVICE);
			if (am == null) return 0;
			ActivityManager.MemoryInfo mi = new ActivityManager.MemoryInfo();
			am.getMemoryInfo(mi);
			return (int) (mi.totalMem / (1024L * 1024L));
		} catch (Throwable ignored) {
			return 0;
		}
	}

	/**
	 * Acquires or releases Android's WifiManager.MulticastLock so UDP LAN beacons are received reliably.
	 */
	public static void setWifiMulticastLock(boolean acquire) {
		synchronized (lanLockGuard) {
			try {
				if (acquire) {
					Context ctx = (appContext != null) ? appContext : instance;
					if (ctx == null) return;
					if (lanMulticastLock == null) {
						WifiManager wm = (WifiManager) ctx.getApplicationContext().getSystemService(Context.WIFI_SERVICE);
						if (wm != null) {
							lanMulticastLock = wm.createMulticastLock("UlisegasLAN");
							lanMulticastLock.setReferenceCounted(false);
						}
					}
					if (lanMulticastLock != null && !lanMulticastLock.isHeld()) {
						lanMulticastLock.acquire();
					}
				} else {
					if (lanMulticastLock != null && lanMulticastLock.isHeld()) {
						lanMulticastLock.release();
					}
				}
			} catch (Throwable ignored) {}
		}
	}

	/**
	 * Dynamically switches the Android launcher icon between default Ulisegas Engine icon
	 * and the original Friday Night Funkin' Boyfriend icon using activity-aliases.
	 */
	public static void setFnfOriginalAppIcon(final boolean enabled) {
		try {
			final Context ctx = (appContext != null) ? appContext : instance;
			if (ctx == null) return;
			final android.content.pm.PackageManager pm = ctx.getPackageManager();
			final String pkg = ctx.getPackageName();
			final android.content.ComponentName defComp = new android.content.ComponentName(pkg, pkg + ".MainActivityDefault");
			final android.content.ComponentName fnfComp = new android.content.ComponentName(pkg, pkg + ".MainActivityFnf");

			final int curFnf = pm.getComponentEnabledSetting(fnfComp);
			final boolean isAlreadyFnf = (curFnf == android.content.pm.PackageManager.COMPONENT_ENABLED_STATE_ENABLED);
			final int curDef = pm.getComponentEnabledSetting(defComp);
			final boolean isAlreadyDef = (curDef == android.content.pm.PackageManager.COMPONENT_ENABLED_STATE_ENABLED
				|| curDef == android.content.pm.PackageManager.COMPONENT_ENABLED_STATE_DEFAULT);

			if (enabled && isAlreadyFnf && !isAlreadyDef) return;
			if (!enabled && isAlreadyDef && !isAlreadyFnf) return;

			if (enabled) {
				pm.setComponentEnabledSetting(fnfComp,
					android.content.pm.PackageManager.COMPONENT_ENABLED_STATE_ENABLED,
					android.content.pm.PackageManager.DONT_KILL_APP);
				pm.setComponentEnabledSetting(defComp,
					android.content.pm.PackageManager.COMPONENT_ENABLED_STATE_DISABLED,
					android.content.pm.PackageManager.DONT_KILL_APP);
			} else {
				pm.setComponentEnabledSetting(defComp,
					android.content.pm.PackageManager.COMPONENT_ENABLED_STATE_ENABLED,
					android.content.pm.PackageManager.DONT_KILL_APP);
				pm.setComponentEnabledSetting(fnfComp,
					android.content.pm.PackageManager.COMPONENT_ENABLED_STATE_DISABLED,
					android.content.pm.PackageManager.DONT_KILL_APP);
			}
		} catch (Throwable t) {
			Log.e("UlisegasIcon", "setFnfOriginalAppIcon failed", t);
		}
	}

	// Native fast APK assets -> /sdcard/.UliEngine/assets extractor (editable like PC)
	private static final Object extAssetsLock = new Object();
	private static volatile boolean extAssetsRunning = false;
	private static volatile boolean extAssetsCancel = false;
	private static volatile String extAssetsState = "idle"; // idle | scanning | running | done | cancelled | error
	private static volatile String extAssetsError = "";
	private static volatile String extAssetsCurrentFile = "";
	private static volatile int extAssetsDoneFiles = 0;
	private static volatile int extAssetsTotalFiles = 0;
	private static volatile long extAssetsDoneBytes = 0L;
	private static volatile long extAssetsTotalBytes = 0L;

	private static String getApkAssetsStamp(Context ctx) {
		try {
			String apkPath = ctx.getApplicationInfo().sourceDir;
			File apkFile = new File(apkPath);
			android.content.pm.PackageInfo pi = ctx.getPackageManager().getPackageInfo(ctx.getPackageName(), 0);
			long vc = (Build.VERSION.SDK_INT >= 28) ? pi.getLongVersionCode() : pi.versionCode;
			String vn = (pi.versionName != null) ? pi.versionName : "";
			return vc + ":" + vn + ":" + apkFile.length() + ":" + apkFile.lastModified();
		} catch (Throwable ignored) {
			return "";
		}
	}

	private static String readSmallTextFile(File f) {
		if (f == null || !f.exists() || !f.isFile()) return null;
		BufferedReader br = null;
		try {
			br = new BufferedReader(new InputStreamReader(new FileInputStream(f), StandardCharsets.UTF_8));
			StringBuilder sb = new StringBuilder();
			String line;
			while ((line = br.readLine()) != null) {
				sb.append(line).append('\n');
			}
			return sb.toString().trim();
		} catch (Throwable ignored) {
			return null;
		} finally {
			if (br != null) try { br.close(); } catch (Throwable ignored) {}
		}
	}

	private static void writeTextFileAtomic(File dest, String content) {
		File tmp = new File(dest.getParentFile(), dest.getName() + ".tmp");
		FileOutputStream fos = null;
		try {
			if (dest.getParentFile() != null && !dest.getParentFile().exists()) dest.getParentFile().mkdirs();
			fos = new FileOutputStream(tmp);
			fos.write(content.getBytes(StandardCharsets.UTF_8));
			fos.flush();
			fos.close();
			fos = null;
			if (dest.exists()) dest.delete();
			tmp.renameTo(dest);
		} catch (Throwable ignored) {
			try { if (tmp.exists()) tmp.delete(); } catch (Throwable ignored2) {}
		} finally {
			if (fos != null) try { fos.close(); } catch (Throwable ignored) {}
		}
	}

	private static long computeFileCrc32(File f) {
		if (f == null || !f.exists() || !f.isFile()) return -1L;
		CRC32 crc = new CRC32();
		InputStream in = null;
		byte[] buf = new byte[65536];
		try {
			in = new FileInputStream(f);
			int n;
			while ((n = in.read(buf)) > 0) crc.update(buf, 0, n);
			return crc.getValue();
		} catch (Throwable ignored) {
			return -1L;
		} finally {
			if (in != null) try { in.close(); } catch (Throwable ignored) {}
		}
	}

	private static HashMap<String, String> loadAssetsManifest(File mf) {
		HashMap<String, String> map = new HashMap<String, String>();
		if (mf == null || !mf.exists() || !mf.isFile()) return map;
		BufferedReader br = null;
		try {
			br = new BufferedReader(new InputStreamReader(new FileInputStream(mf), StandardCharsets.UTF_8));
			String line;
			while ((line = br.readLine()) != null) {
				int tab = line.indexOf('\t');
				if (tab > 0 && tab + 1 < line.length()) {
					map.put(line.substring(0, tab), line.substring(tab + 1).trim());
				}
			}
		} catch (Throwable ignored) {
		} finally {
			if (br != null) try { br.close(); } catch (Throwable ignored) {}
		}
		return map;
	}

	private static void saveAssetsManifest(File mf, HashMap<String, String> map) {
		StringBuilder sb = new StringBuilder(map.size() * 48);
		for (java.util.Map.Entry<String, String> e : map.entrySet()) {
			sb.append(e.getKey()).append('\t').append(e.getValue()).append('\n');
		}
		writeTextFileAtomic(mf, sb.toString());
	}

	private static void backupSmallReplacedAsset(File destRoot, String rel, File outFile) {
		try {
			if (!outFile.exists() || !outFile.isFile() || outFile.length() <= 0L || outFile.length() > 2L * 1024L * 1024L) return;
			File rootParent = destRoot.getParentFile();
			if (rootParent == null) return;
			File bak = new File(new File(rootParent, "backups/assets_prev"), rel);
			File bp = bak.getParentFile();
			if (bp != null && !bp.exists()) bp.mkdirs();
			InputStream in = null;
			FileOutputStream out = null;
			try {
				in = new FileInputStream(outFile);
				out = new FileOutputStream(bak);
				byte[] b = new byte[65536];
				int n;
				while ((n = in.read(b)) > 0) out.write(b, 0, n);
			} finally {
				if (out != null) try { out.close(); } catch (Throwable ignored) {}
				if (in != null) try { in.close(); } catch (Throwable ignored) {}
			}
		} catch (Throwable ignored) {}
	}

	public static boolean needsExternalAssetsSync(final String destDirPath) {
		if (destDirPath == null || destDirPath.trim().length() == 0) return false;
		try {
			File destRoot = new File(destDirPath);
			if (!destRoot.exists() || !destRoot.isDirectory()) return true;
			if (new File(destRoot, ".extracting").exists()) return true;
			String[] kids = destRoot.list();
			if (kids == null) return true;
			boolean hasContent = false;
			for (String k : kids) {
				if (k != null && k.length() > 0 && !k.startsWith(".")) {
					hasContent = true;
					break;
				}
			}
			if (!hasContent) return true;
			Context ctx = getAppContext();
			if (ctx == null) return false;
			String curStamp = getApkAssetsStamp(ctx);
			if (curStamp.length() == 0) return false;
			File mf = new File(destRoot, ".assets_manifest");
			if (!mf.exists()) return true;
			String savedStamp = readSmallTextFile(new File(destRoot, ".assets_stamp"));
			return savedStamp == null || !savedStamp.equals(curStamp);
		} catch (Throwable ignored) {
			return false;
		}
	}

	public static boolean startExternalAssetsExtract(final String destDirPath) {
		if (destDirPath == null || destDirPath.trim().length() == 0) return false;
		synchronized (extAssetsLock) {
			if (extAssetsRunning) return true;
			extAssetsRunning = true;
			extAssetsCancel = false;
			extAssetsState = "scanning";
			extAssetsError = "";
			extAssetsCurrentFile = "";
			extAssetsDoneFiles = 0;
			extAssetsTotalFiles = 0;
			extAssetsDoneBytes = 0L;
			extAssetsTotalBytes = 0L;
		}
		final Context ctx = getAppContext();
		if (ctx == null) {
			synchronized (extAssetsLock) {
				extAssetsRunning = false;
				extAssetsState = "error";
				extAssetsError = "no_context";
			}
			return false;
		}
		final String apkPath = ctx.getApplicationInfo().sourceDir;
		Thread worker = new Thread(new Runnable() {
			@Override
			public void run() {
				ZipFile zf = null;
				File destRoot = new File(destDirPath);
				File marker = new File(destRoot, ".extracting");
				try {
					if (!destRoot.exists() && !destRoot.mkdirs()) {
						throw new Exception("mkdir_failed");
					}
					try {
						FileOutputStream mf = new FileOutputStream(marker);
						mf.write('1');
						mf.close();
					} catch (Throwable ignored) {}

					zf = new ZipFile(apkPath);
					final String prefix = "assets/assets/";
					java.util.ArrayList<ZipEntry> entries = new java.util.ArrayList<ZipEntry>(1800);
					long totalBytes = 0L;
					Enumeration<? extends ZipEntry> en = zf.entries();
					while (en.hasMoreElements()) {
						ZipEntry ze = en.nextElement();
						if (ze == null || ze.isDirectory()) continue;
						String name = ze.getName();
						if (name != null && name.startsWith(prefix) && name.length() > prefix.length()) {
							String rel = name.substring(prefix.length());
							if (rel.contains("..")) continue;
							entries.add(ze);
							long sz = ze.getSize();
							if (sz > 0L) totalBytes += sz;
						}
					}

					// Check free storage before writing ~260 MB
					try {
						android.os.StatFs sf = new android.os.StatFs(destRoot.getAbsolutePath());
						long avail = sf.getAvailableBytes();
						if (avail > 0L && totalBytes > 0L && avail < (totalBytes + 32L * 1024L * 1024L)) {
							try { if (marker.exists()) marker.delete(); } catch (Throwable ignored) {}
							synchronized (extAssetsLock) {
								extAssetsRunning = false;
								extAssetsState = "error";
								extAssetsError = "low_space";
								extAssetsTotalFiles = entries.size();
								extAssetsTotalBytes = totalBytes;
							}
							return;
						}
					} catch (Throwable ignored) {}

					synchronized (extAssetsLock) {
						extAssetsState = "running";
						extAssetsTotalFiles = entries.size();
						extAssetsTotalBytes = totalBytes;
					}

					File manifestFile = new File(destRoot, ".assets_manifest");
					File stampFile = new File(destRoot, ".assets_stamp");
					boolean hadManifest = manifestFile.exists() && manifestFile.isFile();
					HashMap<String, String> prevManifest = hadManifest ? loadAssetsManifest(manifestFile) : new HashMap<String, String>();
					HashMap<String, String> newManifest = new HashMap<String, String>(entries.size());
					String apkStamp = getApkAssetsStamp(ctx);

					byte[] buf = new byte[131072];
					int doneF = 0;
					long doneB = 0L;
					for (int i = 0; i < entries.size(); i++) {
						if (extAssetsCancel) {
							synchronized (extAssetsLock) {
								extAssetsRunning = false;
								extAssetsState = "cancelled";
							}
							return;
						}
						ZipEntry ze = entries.get(i);
						String rel = ze.getName().substring(prefix.length());
						File outFile = new File(destRoot, rel);
						extAssetsCurrentFile = rel;

						long zeSize = ze.getSize();
						long zeCrc = ze.getCrc() & 0xFFFFFFFFL;
						String curTag = zeSize + "|" + zeCrc;
						newManifest.put(rel, curTag);

						boolean shouldExtract = true;
						if (outFile.exists() && outFile.isFile() && outFile.length() > 0L) {
							if (hadManifest) {
								String prevTag = prevManifest.get(rel);
								if (prevTag == null) {
									// File pre-existed outside previous manifest: keep user file intact
									shouldExtract = false;
								} else if (prevTag.equals(curTag)) {
									// APK entry unchanged since last sync: keep disk file (including user edits)
									shouldExtract = false;
								} else {
									// APK updated this file: overwrite ONLY if user did not modify the old copy
									int sep = prevTag.indexOf('|');
									long prevSz = -1L;
									long prevCrc = -1L;
									if (sep > 0) {
										try { prevSz = Long.parseLong(prevTag.substring(0, sep)); } catch (Throwable ignored) {}
										try { prevCrc = Long.parseLong(prevTag.substring(sep + 1)); } catch (Throwable ignored) {}
									}
									boolean matchesOld = (prevSz >= 0L && outFile.length() == prevSz && prevCrc >= 0L && computeFileCrc32(outFile) == prevCrc);
									shouldExtract = matchesOld;
								}
							} else {
								// One-time upgrade from legacy pre-manifest extraction: refresh stale base files (backing up small ones)
								if (zeSize >= 0L && outFile.length() == zeSize && computeFileCrc32(outFile) == zeCrc) {
									shouldExtract = false;
								} else {
									backupSmallReplacedAsset(destRoot, rel, outFile);
									shouldExtract = true;
								}
							}
						}

						if (!shouldExtract) {
							doneF++;
							if (zeSize > 0L) doneB += zeSize;
							extAssetsDoneFiles = doneF;
							extAssetsDoneBytes = doneB;
							continue;
						}

						File parent = outFile.getParentFile();
						if (parent != null && !parent.exists()) {
							parent.mkdirs();
						}
						File tmpOut = new File(parent, outFile.getName() + ".tmp");

						InputStream in = null;
						BufferedOutputStream out = null;
						try {
							in = zf.getInputStream(ze);
							out = new BufferedOutputStream(new FileOutputStream(tmpOut), 131072);
							int n;
							while ((n = in.read(buf)) > 0) {
								if (extAssetsCancel) break;
								out.write(buf, 0, n);
								doneB += n;
								extAssetsDoneBytes = doneB;
							}
							out.flush();
						} finally {
							if (out != null) try { out.close(); } catch (Throwable ignored) {}
							if (in != null) try { in.close(); } catch (Throwable ignored) {}
						}
						if (extAssetsCancel) {
							try { if (tmpOut.exists()) tmpOut.delete(); } catch (Throwable ignored) {}
							synchronized (extAssetsLock) {
								extAssetsRunning = false;
								extAssetsState = "cancelled";
							}
							return;
						}
						if (outFile.exists()) outFile.delete();
						if (!tmpOut.renameTo(outFile)) {
							try { if (tmpOut.exists()) tmpOut.delete(); } catch (Throwable ignored) {}
							throw new Exception("rename_failed:" + rel);
						}
						doneF++;
						extAssetsDoneFiles = doneF;
					}

					saveAssetsManifest(manifestFile, newManifest);
					if (apkStamp.length() > 0) writeTextFileAtomic(stampFile, apkStamp);
					try { if (marker.exists()) marker.delete(); } catch (Throwable ignored) {}
					synchronized (extAssetsLock) {
						extAssetsRunning = false;
						extAssetsState = "done";
						extAssetsDoneFiles = entries.size();
						extAssetsDoneBytes = Math.max(doneB, totalBytes);
					}
				} catch (Throwable t) {
					Log.e("UliAssetsExtract", "Extract failed", t);
					synchronized (extAssetsLock) {
						extAssetsRunning = false;
						extAssetsState = "error";
						extAssetsError = (t.getMessage() != null && t.getMessage().length() > 0) ? t.getMessage() : t.getClass().getSimpleName();
					}
				} finally {
					if (zf != null) try { zf.close(); } catch (Throwable ignored) {}
				}
			}
		}, "UliAssetsExtractor");
		worker.setPriority(Thread.NORM_PRIORITY);
		worker.start();
		return true;
	}

	public static void cancelExternalAssetsExtract() {
		extAssetsCancel = true;
	}

	public static String getExternalAssetsProgressJson() {
		try {
			JSONObject obj = new JSONObject();
			synchronized (extAssetsLock) {
				obj.put("state", extAssetsState);
				obj.put("doneFiles", extAssetsDoneFiles);
				obj.put("totalFiles", extAssetsTotalFiles);
				obj.put("doneBytes", extAssetsDoneBytes);
				obj.put("totalBytes", extAssetsTotalBytes);
				obj.put("file", extAssetsCurrentFile != null ? extAssetsCurrentFile : "");
				obj.put("error", extAssetsError != null ? extAssetsError : "");
			}
			return obj.toString();
		} catch (Throwable ignored) {
			return "{\"state\":\"error\",\"error\":\"json_fail\"}";
		}
	}

	// Native floating top Android IME bar (keeps typed text + autocorrect visible above soft keyboard)
	private static final Object nativeInputLock = new Object();
	private static Dialog nativeInputDialog = null;
	private static EditText nativeInputEdit = null;
	private static volatile boolean nativeInputActive = false;
	private static volatile int nativeInputSeq = 0;
	private static volatile int nativeInputSessionId = 0;
	private static volatile String nativeInputText = "";
	private static volatile boolean nativeInputSubmitted = false;
	private static volatile boolean nativeInputClosed = false;

	private static int dpToPx(Context ctx, float dp) {
		float d = (ctx != null && ctx.getResources() != null) ? ctx.getResources().getDisplayMetrics().density : 2.5f;
		return Math.round(dp * d);
	}

	public static int openNativeTextInput(final String initialText, final String hintText, final int maxLength, final boolean isPassword, final boolean isChatAction) {
		final String safeInit = initialText != null ? initialText : "";
		final String safeHint = hintText != null ? hintText : "";
		final int sessionId;
		synchronized (nativeInputLock) {
			sessionId = ++nativeInputSessionId;
			nativeInputSeq++;
			nativeInputText = safeInit;
			nativeInputSubmitted = false;
			nativeInputClosed = false;
			nativeInputActive = true;
		}
		mainHandler.post(new Runnable() {
			@Override
			public void run() {
				final MainActivity act = instance;
				if (act == null || act.isFinishing()) return;
				synchronized (nativeInputLock) {
					if (sessionId != nativeInputSessionId) return;
				}
				dismissNativeInputDialogOnly();
				try {
					final Dialog dlg = new Dialog(act);
					dlg.requestWindowFeature(Window.FEATURE_NO_TITLE);
					dlg.setCancelable(true);
					dlg.setCanceledOnTouchOutside(true);

					LinearLayout root = new LinearLayout(act);
					root.setOrientation(LinearLayout.VERTICAL);
					int sidePad = dpToPx(act, 24);
					int topPad = dpToPx(act, 14);
					root.setPadding(sidePad, topPad, sidePad, dpToPx(act, 8));

					LinearLayout bar = new LinearLayout(act);
					bar.setOrientation(LinearLayout.HORIZONTAL);
					bar.setGravity(Gravity.CENTER_VERTICAL);
					bar.setPadding(dpToPx(act, 14), dpToPx(act, 8), dpToPx(act, 8), dpToPx(act, 8));
					GradientDrawable barBg = new GradientDrawable();
					barBg.setColor(0xF2151922);
					barBg.setCornerRadius(dpToPx(act, 14));
					barBg.setStroke(dpToPx(act, 1.5f), 0xFF4A80FF);
					bar.setBackground(barBg);

					final EditText edit = new EditText(act);
					edit.setBackgroundColor(Color.TRANSPARENT);
					edit.setTextColor(0xFFF4F7FF);
					edit.setHintTextColor(0xFF7D8AA4);
					edit.setHint(safeHint);
					edit.setTextSize(TypedValue.COMPLEX_UNIT_SP, 15);
					edit.setSingleLine(true);
					edit.setPadding(dpToPx(act, 4), dpToPx(act, 6), dpToPx(act, 8), dpToPx(act, 6));
					if (isPassword) {
						edit.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_PASSWORD);
					} else {
						edit.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_FLAG_CAP_SENTENCES | InputType.TYPE_TEXT_FLAG_AUTO_CORRECT);
					}
					edit.setImeOptions(EditorInfo.IME_FLAG_NO_EXTRACT_UI | (isChatAction ? EditorInfo.IME_ACTION_SEND : EditorInfo.IME_ACTION_DONE));
					if (maxLength > 0) {
						edit.setFilters(new InputFilter[] { new InputFilter.LengthFilter(maxLength) });
					}
					edit.setText(safeInit);
					edit.setSelection(safeInit.length());

					LinearLayout.LayoutParams editLp = new LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1.0f);
					bar.addView(edit, editLp);

					TextView sendBtn = new TextView(act);
					sendBtn.setText(isChatAction ? "Send" : "OK");
					sendBtn.setTextColor(Color.WHITE);
					sendBtn.setTextSize(TypedValue.COMPLEX_UNIT_SP, 14);
					sendBtn.setTypeface(sendBtn.getTypeface(), android.graphics.Typeface.BOLD);
					sendBtn.setGravity(Gravity.CENTER);
					sendBtn.setPadding(dpToPx(act, 16), dpToPx(act, 8), dpToPx(act, 16), dpToPx(act, 8));
					GradientDrawable btnBg = new GradientDrawable();
					btnBg.setColor(0xFF3B82F6);
					btnBg.setCornerRadius(dpToPx(act, 10));
					sendBtn.setBackground(btnBg);
					LinearLayout.LayoutParams btnLp = new LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT);
					btnLp.leftMargin = dpToPx(act, 8);
					bar.addView(sendBtn, btnLp);

					LinearLayout.LayoutParams barLp = new LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
					root.addView(bar, barLp);
					dlg.setContentView(root);

					Window win = dlg.getWindow();
					if (win != null) {
						win.setBackgroundDrawable(new ColorDrawable(Color.TRANSPARENT));
						WindowManager.LayoutParams lp = win.getAttributes();
						lp.gravity = Gravity.TOP | Gravity.FILL_HORIZONTAL;
						lp.width = WindowManager.LayoutParams.MATCH_PARENT;
						lp.height = WindowManager.LayoutParams.WRAP_CONTENT;
						lp.dimAmount = 0.25f;
						if (Build.VERSION.SDK_INT >= 28) {
							lp.layoutInDisplayCutoutMode = WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES;
						}
						win.setAttributes(lp);
						win.addFlags(WindowManager.LayoutParams.FLAG_DIM_BEHIND);
						win.setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_ADJUST_NOTHING | WindowManager.LayoutParams.SOFT_INPUT_STATE_ALWAYS_VISIBLE);
					}

					edit.addTextChangedListener(new TextWatcher() {
						@Override public void beforeTextChanged(CharSequence s, int start, int count, int after) {}
						@Override public void onTextChanged(CharSequence s, int start, int before, int count) {}
						@Override public void afterTextChanged(Editable s) {
							synchronized (nativeInputLock) {
								if (sessionId == nativeInputSessionId) {
									nativeInputText = s != null ? s.toString() : "";
									nativeInputSeq++;
								}
							}
						}
					});

					final Runnable submitAction = new Runnable() {
						@Override
						public void run() {
							synchronized (nativeInputLock) {
								if (sessionId == nativeInputSessionId) {
									Editable cur = edit.getText();
									nativeInputText = cur != null ? cur.toString() : "";
									nativeInputSeq++;
									nativeInputSubmitted = true;
									nativeInputActive = false;
								}
							}
							try {
								InputMethodManager imm = (InputMethodManager) act.getSystemService(Context.INPUT_METHOD_SERVICE);
								if (imm != null) imm.hideSoftInputFromWindow(edit.getWindowToken(), 0);
							} catch (Throwable ignored) {}
							try { dlg.dismiss(); } catch (Throwable ignored) {}
						}
					};

					sendBtn.setOnClickListener(new View.OnClickListener() {
						@Override public void onClick(View v) { submitAction.run(); }
					});

					edit.setOnEditorActionListener(new TextView.OnEditorActionListener() {
						@Override
						public boolean onEditorAction(TextView v, int actionId, KeyEvent event) {
							if (actionId == EditorInfo.IME_ACTION_SEND || actionId == EditorInfo.IME_ACTION_DONE
								|| actionId == EditorInfo.IME_ACTION_GO || actionId == EditorInfo.IME_ACTION_SEARCH
								|| (event != null && event.getKeyCode() == KeyEvent.KEYCODE_ENTER && event.getAction() == KeyEvent.ACTION_DOWN)) {
								submitAction.run();
								return true;
							}
							return false;
						}
					});

					dlg.setOnDismissListener(new DialogInterface.OnDismissListener() {
						@Override
						public void onDismiss(DialogInterface dialog) {
							synchronized (nativeInputLock) {
								if (sessionId == nativeInputSessionId && nativeInputActive) {
									nativeInputActive = false;
									nativeInputClosed = true;
								}
								if (nativeInputDialog == dlg) nativeInputDialog = null;
								if (nativeInputEdit == edit) nativeInputEdit = null;
							}
							try { act.applyCutoutFullscreen(); } catch (Throwable ignored) {}
						}
					});

					nativeInputDialog = dlg;
					nativeInputEdit = edit;
					dlg.show();
					edit.requestFocus();
					edit.postDelayed(new Runnable() {
						@Override
						public void run() {
							try {
								if (!dlg.isShowing()) return;
								edit.requestFocus();
								InputMethodManager imm = (InputMethodManager) act.getSystemService(Context.INPUT_METHOD_SERVICE);
								if (imm != null) imm.showSoftInput(edit, InputMethodManager.SHOW_IMPLICIT);
							} catch (Throwable ignored) {}
						}
					}, 60L);
				} catch (Throwable t) {
					Log.e("UliNativeInput", "Failed to open native input", t);
					synchronized (nativeInputLock) {
						if (sessionId == nativeInputSessionId) {
							nativeInputActive = false;
							nativeInputClosed = true;
						}
					}
				}
			}
		});
		return sessionId;
	}

	private static void dismissNativeInputDialogOnly() {
		try {
			if (nativeInputEdit != null && instance != null) {
				InputMethodManager imm = (InputMethodManager) instance.getSystemService(Context.INPUT_METHOD_SERVICE);
				if (imm != null) imm.hideSoftInputFromWindow(nativeInputEdit.getWindowToken(), 0);
			}
		} catch (Throwable ignored) {}
		try {
			if (nativeInputDialog != null && nativeInputDialog.isShowing()) {
				nativeInputDialog.dismiss();
			}
		} catch (Throwable ignored) {}
		nativeInputDialog = null;
		nativeInputEdit = null;
	}

	public static void closeNativeTextInput() {
		synchronized (nativeInputLock) {
			nativeInputSessionId++;
			nativeInputActive = false;
			nativeInputSubmitted = false;
			nativeInputClosed = false;
		}
		mainHandler.post(new Runnable() {
			@Override
			public void run() {
				dismissNativeInputDialogOnly();
				if (instance != null) {
					try { instance.applyCutoutFullscreen(); } catch (Throwable ignored) {}
				}
			}
		});
	}

	public static String pollNativeTextInputJson() {
		try {
			JSONObject obj = new JSONObject();
			synchronized (nativeInputLock) {
				obj.put("session", nativeInputSessionId);
				obj.put("active", nativeInputActive);
				obj.put("seq", nativeInputSeq);
				obj.put("text", nativeInputText != null ? nativeInputText : "");
				obj.put("submitted", nativeInputSubmitted);
				obj.put("closed", nativeInputClosed);
				nativeInputSubmitted = false;
				nativeInputClosed = false;
			}
			return obj.toString();
		} catch (Throwable ignored) {
			return "{\"session\":0,\"active\":false,\"seq\":0,\"text\":\"\",\"submitted\":false,\"closed\":false}";
		}
	}

	private static volatile boolean pendingLowMemoryTrim = false;
	private static volatile String pendingBenchSpec = "";

	private void handleBenchIntent(Intent intent) {
		if (intent == null) return;
		try {
			if (intent.hasExtra("bench")) {
				String spec = intent.getStringExtra("bench");
				if (spec != null && !spec.trim().isEmpty()) {
					pendingBenchSpec = spec.trim();
					Log.i("trace", "[T:BENCH_INTENT] " + pendingBenchSpec);
				}
			}
		} catch (Throwable ignored) {}
	}

	public static String consumePendingBenchSpec() {
		String spec = pendingBenchSpec;
		pendingBenchSpec = "";
		return spec != null ? spec : "";
	}

	public static boolean consumeLowMemoryTrim() {
		if (pendingLowMemoryTrim) {
			pendingLowMemoryTrim = false;
			return true;
		}
		return false;
	}

	@Override
	public void onTrimMemory(int level) {
		super.onTrimMemory(level);
		// Skip TRIM_MEMORY_UI_HIDDEN (20); flag only real memory pressure levels.
		if (level == ComponentCallbacks2.TRIM_MEMORY_RUNNING_LOW
			|| level == ComponentCallbacks2.TRIM_MEMORY_RUNNING_CRITICAL
			|| level >= ComponentCallbacks2.TRIM_MEMORY_BACKGROUND) {
			pendingLowMemoryTrim = true;
		}
	}

	@Override
	public void onLowMemory() {
		super.onLowMemory();
		pendingLowMemoryTrim = true;
	}

	@Override
	public void onWindowFocusChanged(boolean hasFocus) {
		super.onWindowFocusChanged(hasFocus);
		if (hasFocus) {
			applyCutoutFullscreen();
		}
	}

	private void applyCutoutFullscreen() {
		getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
		WindowManager.LayoutParams lp = getWindow().getAttributes();
		if (Build.VERSION.SDK_INT >= 28) {
			lp.layoutInDisplayCutoutMode = WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES;
		}
		lp.preferredRefreshRate = 60.0f;
		getWindow().setAttributes(lp);
		getWindow().getDecorView().setSystemUiVisibility(
			View.SYSTEM_UI_FLAG_LAYOUT_STABLE
			| View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION
			| View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN
			| View.SYSTEM_UI_FLAG_HIDE_NAVIGATION
			| View.SYSTEM_UI_FLAG_FULLSCREEN
			| View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY
		);
	}
}
