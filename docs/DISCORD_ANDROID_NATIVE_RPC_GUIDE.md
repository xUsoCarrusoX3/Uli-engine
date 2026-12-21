# Guía Técnica Completa: Discord Rich Presence Nativo en Android (Zero-Login, Zero-SDK, Binder IPC)

> **Propósito de este documento**: Esta guía documenta al 100% el protocolo interno de **Discord Social SDK RPC en Android** (`com.discord/.socialrpc.DiscordRpcService`) descubierto mediante ingeniería inversa de la app oficial de Discord para Android (`com.discord`) y juegos que lo implementan (como *Swiff* y *Ulisegas Engine*). Está estructurada para que **cualquier desarrollador o Agente de IA** pueda implementar Discord Rich Presence nativo en cualquier proyecto o motor de Android en minutos, **sin apps externas (sin Kizzy), sin pedir inicio de sesión/tokens al usuario y sin añadir librerías `.so` pesadas**.

---

## 1. ¿Cómo funciona internamente? (Arquitectura)

La aplicación oficial de Discord para Android (`com.discord` y `com.discord.debug`) incluye un servicio `Service` exportado en su `AndroidManifest.xml`:

- **Componente**: `com.discord/com.discord.socialrpc.DiscordRpcService`
- **Intent Action**: `"com.discord.socialsdk.rpc.IDiscordRpcService"`

Cuando un juego o aplicación en el teléfono se enlaza a este servicio mediante `Context.bindService(...)`:

```
+-----------------------------------+         Android Binder IPC          +----------------------------------------+
|       Tu Juego / App Android      |  ================================>  |     App Oficial de Discord Android     |
|                                   |   1. bindService(IDiscordRpcService)|             (com.discord)              |
|  - Sin login OAuth                |   2. connect(appId, "1", callback)  |                                        |
|  - Sin tokens del usuario         |   3. sendFrame({"cmd":"SET_ACTIVITY"|  - Verifica sesión activa en Discord   |
|  - 0 KB de librerías nativas (.so)|      ,"args":{"activity":{...}}})   |  - Hace cola/debounce cada 5000 ms     |
+-----------------------------------+  <================================  |  - Envía POST a:                       |
                                        callback.onFrame("READY" / ACK)   |    /users/@me/headless-sessions        |
                                                                          |  - IBinder.linkToDeath: limpia el RPC  |
                                                                          |    automáticamente al cerrar el juego  |
                                                                          +----------------------------------------+
```

### Ventajas clave de hablar directamente con el protocolo Binder
1. **Cero Login / Cero Credenciales**: El juego jamás pide cuenta de Discord ni abre el navegador. Si el usuario tiene la app oficial de Discord instalada y con sesión iniciada en su teléfono, el Rich Presence aparece automáticamente en su perfil (`Jugando a ...`).
2. **Cero Apps de Terceros**: No requiere instalar Kizzy ni servicios de accesibilidad.
3. **Cero Peso Extra (`0 KB` vs `~10 MB`)**: El SDK C++ oficial (`libdiscord_partner_sdk.so`, ~8.64 MB) únicamente envuelve una clase Java (`com.discord.socialsdk.DiscordRpcClient`) que hace `bindService` y envía un `String` JSON por `Parcel`. Implementando la llamada Binder directamente en Java/Kotlin te ahorras los ~10 MB de binarios nativos.
4. **Limpieza Automática (`linkToDeath`)**: Si el usuario cierra el juego o el proceso muere, `com.discord` detecta la muerte del `IBinder` y llama automáticamente a `/users/@me/headless-sessions/delete` para borrar el estado de actividad.

---

## 2. Especificación Exacta del Protocolo Binder (AIDL)

El protocolo consta de **3 interfaces `IInterface` de Android Binder**. No es necesario compilar archivos `.aidl` si usas `Parcel.writeInterfaceToken(...)` y `IBinder.transact(...)` directamente (lo cual facilita inyectarlo en cualquier motor como Haxe/Lime, Unity, Godot, Unreal o Android Studio).

### 2.1. `com.discord.socialsdk.rpc.IDiscordRpcService`
Es el `IBinder` que recibes en `ServiceConnection.onServiceConnected(ComponentName name, IBinder service)`.

- **Descriptor**: `"com.discord.socialsdk.rpc.IDiscordRpcService"`
- **Transacción `1` (`connect`)**:
  - **Firma lógica**: `IDiscordRpcConnection connect(long applicationId, String version, IDiscordRpcCallback callback)`
  - **Escritura en `data` (`Parcel`)**:
    1. `data.writeInterfaceToken("com.discord.socialsdk.rpc.IDiscordRpcService");`
    2. `data.writeLong(applicationId);` *(El Application ID / Client ID numérico de tu app en el Discord Developer Portal, ej. `1571678438950043708L`)*
    3. `data.writeString("1");` *(Versión del protocolo RPC; siempre `"1"`)*
    4. `data.writeStrongBinder(callbackBinder);` *(Tu instancia de `Binder` que implementa `IDiscordRpcCallback`)*
  - **Invocación**: `service.transact(1, data, reply, 0);`
  - **Lectura en `reply` (`Parcel`)**:
    1. `reply.readException();`
    2. `IBinder connectionBinder = reply.readStrongBinder();` *(Instancia remota de `IDiscordRpcConnection`; si devuelve `null`, el handshake fue rechazado porque se superó el límite de 10 sesiones simultáneas)*

---

### 2.2. `com.discord.socialsdk.rpc.IDiscordRpcCallback`
Es un `android.os.Binder` creado por tu juego y enviado a Discord en el tercer parámetro de `connect(...)`.

- **Descriptor**: `"com.discord.socialsdk.rpc.IDiscordRpcCallback"`
- **Transacción `1` (`onFrame`)**:
  - **Firma lógica**: `void onFrame(String frame)`
  - **Lectura en `data`**:
    1. `data.enforceInterface("com.discord.socialsdk.rpc.IDiscordRpcCallback");`
    2. `String frame = data.readString();`
    3. `reply.writeNoException();`
  - **Qué envía Discord aquí**:
    - Al conectar exitosamente, Discord envía el frame `READY`:
      ```json
      {
        "cmd": "DISPATCH",
        "evt": "READY",
        "nonce": null,
        "data": {
          "v": 1,
          "config": {},
          "user": {
            "id": "0",
            "username": "Discord User",
            "discriminator": "0",
            "bot": false,
            "flags": 0,
            "premium_type": 0
          }
        }
      }
      ```
    - Al procesar un `SET_ACTIVITY`, Discord responde con un ACK o un `ERROR` (`"invalid activity"`).
- **Transacción `2` (`onClose`)**:
  - **Firma lógica**: `void onClose(int code, String message)`
  - **Lectura en `data`**:
    1. `data.enforceInterface("com.discord.socialsdk.rpc.IDiscordRpcCallback");`
    2. `int closeCode = data.readInt();`
    3. `String closeMessage = data.readString();`
    4. `reply.writeNoException();`
  - **Códigos comunes**:
    - `1000`: `"Not authenticated"` (el usuario no ha iniciado sesión en la app de Discord) o `"Authentication changed"`.
    - `1006`: Cierre anormal / desconexión del servicio.

---

### 2.3. `com.discord.socialsdk.rpc.IDiscordRpcConnection`
Es el `IBinder` devuelto por `IDiscordRpcService.connect(...)`.

- **Descriptor**: `"com.discord.socialsdk.rpc.IDiscordRpcConnection"`
- **Transacción `1` (`sendFrame`)**:
  - **Firma lógica**: `void sendFrame(String frameJson)`
  - **Escritura en `data`**:
    1. `data.writeInterfaceToken("com.discord.socialsdk.rpc.IDiscordRpcConnection");`
    2. `data.writeString(frameJson);`
  - **Invocación**: `connectionBinder.transact(1, data, reply, 0);`
  - **Lectura en `reply`**: `reply.readException();`
- **Transacción `2` (`disconnect`)**:
  - **Firma lógica**: `void disconnect()`
  - **Escritura en `data`**:
    1. `data.writeInterfaceToken("com.discord.socialsdk.rpc.IDiscordRpcConnection");`
  - **Invocación**: `connectionBinder.transact(2, data, reply, 0);`
  - **Lectura en `reply`**: `reply.readException();`

---

## 3. Formato JSON Exacto de `SET_ACTIVITY` y Reglas de Validación de `com.discord`

Dentro de `com.discord`, la clase `SocialRpcSessionManager` parsea el JSON enviado a `sendFrame(String)`. **Solo acepta el comando `"SET_ACTIVITY"`**.

### 3.1. Frame para mostrar/actualizar Rich Presence
```json
{
  "cmd": "SET_ACTIVITY",
  "nonce": "1",
  "args": {
    "activity": {
      "name": "Nombre de tu Juego",
      "type": 0,
      "details": "Story Mode",
      "state": "Satin Panties (Nightmare)",
      "timestamps": {
        "start": 1763467200000,
        "end": 1763467320000
      },
      "assets": {
        "large_text": "Versión 1.7.0"
      }
    }
  }
}
```

### 3.2. Frame para limpiar/ocultar Rich Presence (sin desconectar)
```json
{
  "cmd": "SET_ACTIVITY",
  "nonce": "2",
  "args": {
    "activity": null
  }
}
```

### 3.3. Reglas críticas del validador interno de Discord Android (`SocialRpcSessionManager`)
Al recibir `args.activity`, la app de Discord en Android realiza las siguientes transformaciones antes de hacer `POST https://discord.com/api/v9/users/@me/headless-sessions`:

1. **Inyección automática**:
   - Inyecta `"application_id": "<tu_app_id>"` (usando el `long applicationId` que pasaste en `connect()`).
   - Inyecta `"platform": "android"`.
   - Si `"name"` no existe o está vacío, pone `"name": "Game"`. **Recomendación**: envía siempre `"name": "Nombre de tu Juego"`.
   - Si `"type"` no existe, pone `"type": 0` (`Playing`).
2. **Regla crítica de `assets` (`large_image` y `small_image`)**:
   - En PC (`discord-rpc`), el cliente de escritorio convierte nombres cortos de assets (como `"icon"` o `"dad"`) consultando `/oauth2/applications/<id>/assets`.
   - **En Android, `com.discord` NO resuelve nombres cortos de assets**: reenvía el objeto `assets` directamente a `/users/@me/headless-sessions`.
   - Por lo tanto:
     - **Si omites `large_image`**, Discord muestra **automáticamente el ícono oficial de tu aplicación** configurado en el Discord Developer Portal para ese `applicationId`.
     - Si deseas enviar `large_image` o `small_image`, el valor **DEBE** ser:
       - Una URL completa `https://...` (por ejemplo: `"https://cdn.discordapp.com/app-assets/<APP_ID>/<ASSET_ID>.png"` o `"https://cdn.discordapp.com/app-icons/<APP_ID>/<ICON_HASH>.png"`), o
       - Un identificador `mp:...` de Discord Media Proxy, o
       - Un ID numérico de asset de Discord (solo dígitos, ej. `"1545154393664393278"`).
     - **Nunca envíes claves de texto arbitrarias** (como `"icon"` o `"bf"`) en `large_image`/`small_image`, o el endpoint `/users/@me/headless-sessions` devolverá HTTP 400.
3. **Regla de `timestamps` (`start` y `end`)**:
   - Discord Android acepta timestamps tanto en **segundos** (10 dígitos) como en **milisegundos** (13 dígitos; si detecta longitud `<= 11` dígitos, lo multiplica por `1000L` automáticamente).
   - **No envíes `"start": 0` ni `"end": 0`**: incluye las claves `"start"` y `"end"` únicamente cuando sean mayores que `0`.
4. **Regla de `party`**:
   - Si envías `"party": { "id": "party_123", "size": [1, 4] }`, Discord Android convierte automáticamente `"size": [1, 4]` a `{"current": 1, "max": 4}` y elimina `"privacy"` si estuviera presente.
5. **Cola y Rate-Limiting automático (5 segundos)**:
   - `com.discord` mantiene una cola interna por sesión y envía la última actividad a los servidores de Discord como máximo cada **5000 ms (5 segundos)**. Puedes llamar a `sendFrame` cada vez que cambie la escena o canción sin preocuparte por saturar la red.

---

## 4. Guía Paso a Paso para Implementar en Cualquier Proyecto Android

### Paso 1: Declarar `<queries>` en `AndroidManifest.xml` (Obligatorio en Android 11+ / API 30+)

En Android 11 (API 30) o superior, el sistema oculta las demás aplicaciones instaladas a menos que las declares en `<queries>`. Sin esto, `resolveService` y `bindService` devolverán `null`/`false`.

Agrega este bloque `<queries>` dentro de `<manifest ...>` (fuera de `<application>`):

```xml
<manifest xmlns:android="http://schemas.android.com/apk/res/android"
    package="tu.paquete.juego">

    <!-- Permisos normales de tu app -->
    <uses-permission android:name="android.permission.INTERNET" />

    <!-- OBLIGATORIO para que Android 11+ permita descubrir y enlazar con el RPC de Discord -->
    <queries>
        <package android:name="com.discord" />
        <intent>
            <action android:name="com.discord.socialsdk.rpc.IDiscordRpcService" />
        </intent>
    </queries>

    <application ...>
        ...
    </application>
</manifest>
```

---

### Paso 2: Clase Java Autónoma (`DiscordAndroidRpc.java`) — Cero Dependencias

Puedes crear este archivo `DiscordAndroidRpc.java` en tu proyecto Android (o pegar sus métodos estáticos directamente dentro de tu `MainActivity.java`):

```java
package tu.paquete.juego;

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
```

---

## 5. Cómo Conectarlo según el Motor o Lenguaje

### Caso A: Android Nativo (Java / Kotlin)
1. En `MainActivity.onCreate(...)`:
   ```java
   DiscordAndroidRpc.init(this, "1571678438950043708", "Mi Juego");
   DiscordAndroidRpc.updatePresence("En el Menú Principal", null, null, null, "v1.0", 0, 0);
   ```
2. Cuando empieza una partida/canción:
   ```java
   long nowSec = System.currentTimeMillis() / 1000L;
   DiscordAndroidRpc.updatePresence("Jugando Nivel 1", "Difícil", null, null, "v1.0", nowSec, nowSec + 120);
   ```
3. En `MainActivity.onDestroy()`:
   ```java
   DiscordAndroidRpc.shutdown();
   ```

### Caso B: Haxe / Lime / OpenFL / Psych Engine (FNF)
1. En `Project.xml`:
   ```xml
   <define name="DISCORD_ALLOWED" if="desktop || android" />
   <haxelib name="hxdiscord_rpc" version="1.2.4" if="DISCORD_ALLOWED desktop"/>
   ```
2. En `source/backend/Discord.hx`:
   Usa `lime.system.JNI.createStaticMethod` bajo `#if android`:
   ```haxe
   #if android
   _connectRpcFn = JNI.createStaticMethod('tu/paquete/juego/MainActivity', 'connectDiscordRpc', '(Ljava/lang/String;)V');
   _updateRpcFn  = JNI.createStaticMethod('tu/paquete/juego/MainActivity', 'updateDiscordRpc', '(Ljava/lang/String;Ljava/lang/String;Ljava/lang/String;Ljava/lang/String;Ljava/lang/String;II)V');
   _shutdownRpcFn = JNI.createStaticMethod('tu/paquete/juego/MainActivity', 'shutdownDiscordRpc', '()V');
   #end
   ```

### Caso C: Unity (C#)
Usa `AndroidJavaClass` sin necesidad de plugins `.aar`:
```csharp
using UnityEngine;

public static class DiscordAndroidBridge {
    private static AndroidJavaClass rpcClass;

    public static void Init(string clientId, string gameName) {
        #if UNITY_ANDROID && !UNITY_EDITOR
        using (var unityPlayer = new AndroidJavaClass("com.unity3d.player.UnityPlayer")) {
            var activity = unityPlayer.GetStatic<AndroidJavaObject>("currentActivity");
            rpcClass = new AndroidJavaClass("tu.paquete.juego.DiscordAndroidRpc");
            rpcClass.CallStatic("init", activity, clientId, gameName);
        }
        #endif
    }

    public static void UpdatePresence(string details, string state, long startSec = 0, long endSec = 0) {
        #if UNITY_ANDROID && !UNITY_EDITOR
        rpcClass?.CallStatic("updatePresence", details, state, "", "", Application.version, startSec, endSec);
        #endif
    }

    public static void Shutdown() {
        #if UNITY_ANDROID && !UNITY_EDITOR
        rpcClass?.CallStatic("shutdown");
        #endif
    }
}
```

---

## 6. Instrucciones Directas para un Agente de IA (Checklist de Ejecución)

Si eres un **Agente de IA** y el usuario te pide agregar Discord Rich Presence nativo en Android usando esta guía, sigue exactamente estos pasos:

1. **Ubica el `AndroidManifest.xml`** del proyecto (o la plantilla en `templates/android/AndroidManifest.xml` si es Lime/OpenFL) e inserta el bloque `<queries>` con `<package android:name="com.discord" />` y `<intent><action android:name="com.discord.socialsdk.rpc.IDiscordRpcService" /></intent>`.
2. **Inyecta el cliente Binder IPC** (`DiscordAndroidRpc.java` o los métodos estáticos dentro de `MainActivity.java`).
   - Asegúrate de usar el `clientID` (Application ID) numérico del proyecto y el nombre del juego en `activity.put("name", "...")`.
   - Asegúrate de llamar a `shutdownDiscordRpc()` en `onDestroy()`.
   - **Importante**: Filtra `large_image` y `small_image` con `isSupportedAssetValue(...)` para no enviar nombres cortos de assets no numéricos (como `"icon"` o `"bf"`) que causarían error HTTP 400 en `/users/@me/headless-sessions`.
3. **Conecta el código del juego** (por ejemplo, `Discord.hx` mediante `lime.system.JNI`, o C++/C# mediante JNI) a los métodos estáticos Java `connectDiscordRpc`, `updateDiscordRpc` y `shutdownDiscordRpc`.
4. **Verifica la instalación con ADB**:
   - Tras compilar e instalar el APK, ejecuta:
     ```bash
     adb shell "dumpsys package <PACKAGE_NAME> | grep -i -E 'queries|discord' -A 5"
     ```
   - Confirma que aparezca:
     ```text
     queriesPackages=[com.discord]
     queriesIntents=[Intent { act=com.discord.socialsdk.rpc.IDiscordRpcService }]
     ```
   - Verifica en `adb logcat -s UlisegasDiscordRPC DiscordAndroidRPC` que no haya errores `Failed to handshake` ni `bindService failed`.
