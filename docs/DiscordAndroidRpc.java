package com.ulisegas.ulisegasengine;

import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.content.ServiceConnection;
import android.content.pm.PackageManager;
import android.os.Binder;
import android.os.Handler;
import android.os.IBinder;
import android.os.IInterface;
import android.os.Looper;
import android.os.Parcel;
import android.os.RemoteException;
import android.util.Log;

import org.json.JSONObject;

/**
 * Zero-login, zero-SDK native Android Discord Rich Presence client.
 * Communicates directly with the official Discord Android app (com.discord)
 * via its exported Binder IPC service: com.discord.socialsdk.rpc.IDiscordRpcService.
 */
public final class DiscordAndroidRpc {
    private static final String TAG = "DiscordAndroidRPC";
    private static final String RPC_ACTION = "com.discord.socialsdk.rpc.IDiscordRpcService";
    private static final String SERVICE_DESC = "com.discord.socialsdk.rpc.IDiscordRpcService";
    private static final String CONN_DESC = "com.discord.socialsdk.rpc.IDiscordRpcConnection";
    private static final String CALLBACK_DESC = "com.discord.socialsdk.rpc.IDiscordRpcCallback";
    private static final String[] DISCORD_PACKAGES = new String[] { "com.discord", "com.discord.debug" };

    private static final Handler mainHandler = new Handler(Looper.getMainLooper());
    private static Context appContext;
    private static String appDisplayName = "Game";
    private static long discordAppId = 0L;
    private static boolean bound = false;
    private static boolean ready = false;
    private static IBinder connectionBinder = null;
    private static String pendingActivityFrame = null;
    private static int nonceCounter = 1;

    private static final Binder callbackBinder = new Binder() {
        {
            attachInterface(new IInterface() {
                @Override
                public IBinder asBinder() {
                    return callbackBinder;
                }
            }, CALLBACK_DESC);
        }

        @Override
        protected boolean onTransact(int code, Parcel data, Parcel reply, int flags) throws RemoteException {
            if (code >= 1 && code <= 0x00ffffff) {
                data.enforceInterface(CALLBACK_DESC);
            }
            if (code == INTERFACE_TRANSACTION) {
                if (reply != null) reply.writeString(CALLBACK_DESC);
                return true;
            }
            if (code == 1) { // IDiscordRpcCallback.onFrame(String frame)
                final String frame = data.readString();
                if (reply != null) reply.writeNoException();
                mainHandler.post(new Runnable() {
                    @Override
                    public void run() {
                        if (frame != null && frame.contains("\"READY\"")) {
                            ready = true;
                            if (pendingActivityFrame != null) {
                                sendFrameInternal(pendingActivityFrame);
                            }
                        }
                    }
                });
                return true;
            } else if (code == 2) { // IDiscordRpcCallback.onClose(int code, String message)
                final int closeCode = data.readInt();
                final String closeMsg = data.readString();
                if (reply != null) reply.writeNoException();
                Log.w(TAG, "Discord RPC closed (" + closeCode + "): " + closeMsg);
                mainHandler.post(new Runnable() {
                    @Override
                    public void run() {
                        ready = false;
                        connectionBinder = null;
                    }
                });
                return true;
            }
            return super.onTransact(code, data, reply, flags);
        }
    };

    private static final ServiceConnection serviceConnection = new ServiceConnection() {
        @Override
        public void onServiceConnected(ComponentName name, IBinder service) {
            if (service == null) return;
            Parcel data = Parcel.obtain();
            Parcel reply = Parcel.obtain();
            try {
                data.writeInterfaceToken(SERVICE_DESC);
                data.writeLong(discordAppId);
                data.writeString("1");
                data.writeStrongBinder(callbackBinder);
                service.transact(1, data, reply, 0); // IDiscordRpcService.connect
                reply.readException();
                connectionBinder = reply.readStrongBinder();
                if (connectionBinder != null && pendingActivityFrame != null) {
                    sendFrameInternal(pendingActivityFrame);
                }
            } catch (Throwable t) {
                Log.e(TAG, "Handshake failed with Discord RPC service", t);
                connectionBinder = null;
            } finally {
                reply.recycle();
                data.recycle();
            }
        }

        @Override
        public void onServiceDisconnected(ComponentName name) {
            ready = false;
            connectionBinder = null;
            bound = false;
        }
    };

    public static void init(Context context, String clientIdStr, String gameName) {
        if (context != null) {
            appContext = context.getApplicationContext();
        }
        if (gameName != null && !gameName.trim().isEmpty()) {
            appDisplayName = gameName.trim();
        }
        connect(clientIdStr);
    }

    public static void connect(final String clientIdStr) {
        mainHandler.post(new Runnable() {
            @Override
            public void run() {
                if (appContext == null || clientIdStr == null) return;
                long parsedId;
                try {
                    parsedId = Long.parseLong(clientIdStr.trim());
                } catch (Throwable t) {
                    Log.e(TAG, "Invalid Discord Application ID: " + clientIdStr);
                    return;
                }
                if (bound && discordAppId == parsedId && connectionBinder != null) {
                    return;
                }
                if (bound) {
                    shutdownInternal();
                }
                discordAppId = parsedId;
                Intent intent = resolveServiceIntent(appContext);
                if (intent == null) {
                    Log.d(TAG, "Discord Android app not installed or RPC service unavailable");
                    return;
                }
                try {
                    bound = appContext.bindService(intent, serviceConnection, Context.BIND_AUTO_CREATE);
                } catch (Throwable t) {
                    Log.w(TAG, "bindService failed", t);
                    bound = false;
                }
            }
        });
    }

    public static void updatePresence(
        final String details,
        final String state,
        final String smallImageKey,
        final String largeImageKey,
        final String largeImageText,
        final long startTimestampSec,
        final long endTimestampSec
    ) {
        mainHandler.post(new Runnable() {
            @Override
            public void run() {
                try {
                    JSONObject activity = new JSONObject();
                    activity.put("name", appDisplayName);
                    activity.put("type", 0);

                    String cleanDetails = clipText(details);
                    if (cleanDetails != null) activity.put("details", cleanDetails);

                    String cleanState = clipText(state);
                    if (cleanState != null) activity.put("state", cleanState);

                    if (startTimestampSec > 0 || endTimestampSec > 0) {
                        JSONObject timestamps = new JSONObject();
                        if (startTimestampSec > 0) timestamps.put("start", startTimestampSec * 1000L);
                        if (endTimestampSec > 0) timestamps.put("end", endTimestampSec * 1000L);
                        activity.put("timestamps", timestamps);
                    }

                    JSONObject assets = new JSONObject();
                    String cleanLargeText = clipText(largeImageText);
                    if (cleanLargeText != null) assets.put("large_text", cleanLargeText);
                    if (isSupportedAssetValue(largeImageKey)) assets.put("large_image", largeImageKey.trim());
                    if (isSupportedAssetValue(smallImageKey)) assets.put("small_image", smallImageKey.trim());
                    if (assets.length() > 0) {
                        activity.put("assets", assets);
                    }

                    JSONObject args = new JSONObject();
                    args.put("activity", activity);

                    JSONObject frame = new JSONObject();
                    frame.put("cmd", "SET_ACTIVITY");
                    frame.put("nonce", String.valueOf(nonceCounter++));
                    frame.put("args", args);

                    pendingActivityFrame = frame.toString();
                    if (!bound && discordAppId != 0L) {
                        connect(String.valueOf(discordAppId));
                    } else if (connectionBinder != null) {
                        sendFrameInternal(pendingActivityFrame);
                    }
                } catch (Throwable t) {
                    Log.w(TAG, "updatePresence error", t);
                }
            }
        });
    }

    public static void clearPresence() {
        mainHandler.post(new Runnable() {
            @Override
            public void run() {
                try {
                    JSONObject args = new JSONObject();
                    args.put("activity", JSONObject.NULL);

                    JSONObject frame = new JSONObject();
                    frame.put("cmd", "SET_ACTIVITY");
                    frame.put("nonce", String.valueOf(nonceCounter++));
                    frame.put("args", args);

                    pendingActivityFrame = null;
                    sendFrameInternal(frame.toString());
                } catch (Throwable ignored) {}
            }
        });
    }

    public static void shutdown() {
        mainHandler.post(new Runnable() {
            @Override
            public void run() {
                shutdownInternal();
            }
        });
    }

    private static Intent resolveServiceIntent(Context ctx) {
        PackageManager pm = ctx.getPackageManager();
        if (pm == null) return null;
        for (String pkg : DISCORD_PACKAGES) {
            Intent intent = new Intent(RPC_ACTION).setPackage(pkg);
            if (pm.resolveService(intent, 0) != null) {
                return intent;
            }
        }
        return null;
    }

    private static void sendFrameInternal(String frameJson) {
        if (connectionBinder == null || frameJson == null) return;
        Parcel data = Parcel.obtain();
        Parcel reply = Parcel.obtain();
        try {
            data.writeInterfaceToken(CONN_DESC);
            data.writeString(frameJson);
            connectionBinder.transact(1, data, reply, 0); // IDiscordRpcConnection.sendFrame
            reply.readException();
        } catch (Throwable t) {
            Log.w(TAG, "sendFrame failed", t);
        } finally {
            reply.recycle();
            data.recycle();
        }
    }

    private static void shutdownInternal() {
        pendingActivityFrame = null;
        ready = false;
        if (connectionBinder != null) {
            Parcel data = Parcel.obtain();
            Parcel reply = Parcel.obtain();
            try {
                data.writeInterfaceToken(CONN_DESC);
                connectionBinder.transact(2, data, reply, 0); // IDiscordRpcConnection.disconnect
                reply.readException();
            } catch (Throwable ignored) {
            } finally {
                reply.recycle();
                data.recycle();
            }
            connectionBinder = null;
        }
        if (bound && appContext != null) {
            try {
                appContext.unbindService(serviceConnection);
            } catch (Throwable ignored) {}
            bound = false;
        }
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

    private static String clipText(String text) {
        if (text == null) return null;
        String s = text.trim();
        if (s.isEmpty()) return null;
        return (s.length() <= 128) ? s : s.substring(0, 127).trim() + "…";
    }
}
