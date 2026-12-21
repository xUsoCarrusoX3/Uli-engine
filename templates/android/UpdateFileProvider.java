package com.ulisegas.ulisegasengine;

import android.content.ContentProvider;
import android.content.ContentValues;
import android.content.Context;
import android.database.Cursor;
import android.database.MatrixCursor;
import android.net.Uri;
import android.os.ParcelFileDescriptor;
import android.provider.OpenableColumns;

import java.io.File;
import java.io.FileNotFoundException;
import java.io.IOException;

/**
 * Lightweight, zero-dependency ContentProvider serving cached in-app APK updates
 * exclusively from `<cacheDir>/updates/*.apk` to Android's system PackageInstaller.
 */
public class UpdateFileProvider extends ContentProvider {
	public static final String AUTHORITY_SUFFIX = ".updateprovider";

	public static Uri getUriForApk(Context ctx, File apkFile) {
		return new Uri.Builder()
			.scheme("content")
			.authority(ctx.getPackageName() + AUTHORITY_SUFFIX)
			.appendPath("updates")
			.appendPath(apkFile.getName())
			.build();
	}

	private File resolveSafeApkFile(Uri uri) throws FileNotFoundException {
		Context ctx = getContext();
		if (ctx == null || uri == null) {
			throw new FileNotFoundException("Invalid context or URI");
		}
		String fileName = uri.getLastPathSegment();
		if (fileName == null || fileName.isEmpty() || fileName.contains("/") || fileName.contains("\\") || fileName.contains("..")) {
			throw new FileNotFoundException("Invalid APK filename");
		}
		if (!fileName.toLowerCase(java.util.Locale.US).endsWith(".apk")) {
			throw new FileNotFoundException("Only .apk files are served");
		}
		File updatesDir = new File(ctx.getCacheDir(), "updates");
		File target = new File(updatesDir, fileName);
		try {
			String baseCanon = updatesDir.getCanonicalPath();
			String targetCanon = target.getCanonicalPath();
			if (!targetCanon.startsWith(baseCanon + File.separator)) {
				throw new FileNotFoundException("Path escapes updates directory");
			}
		} catch (IOException e) {
			throw new FileNotFoundException("Canonical path check failed");
		}
		if (!target.isFile()) {
			throw new FileNotFoundException("APK not found: " + fileName);
		}
		return target;
	}

	@Override
	public boolean onCreate() {
		return true;
	}

	@Override
	public String getType(Uri uri) {
		return "application/vnd.android.package-archive";
	}

	@Override
	public ParcelFileDescriptor openFile(Uri uri, String mode) throws FileNotFoundException {
		File f = resolveSafeApkFile(uri);
		return ParcelFileDescriptor.open(f, ParcelFileDescriptor.MODE_READ_ONLY);
	}

	@Override
	public Cursor query(Uri uri, String[] projection, String selection, String[] selectionArgs, String sortOrder) {
		try {
			File f = resolveSafeApkFile(uri);
			String[] cols = (projection != null && projection.length > 0)
				? projection
				: new String[] { OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE };
			MatrixCursor cursor = new MatrixCursor(cols, 1);
			Object[] row = new Object[cols.length];
			for (int i = 0; i < cols.length; i++) {
				if (OpenableColumns.DISPLAY_NAME.equals(cols[i])) {
					row[i] = f.getName();
				} else if (OpenableColumns.SIZE.equals(cols[i])) {
					row[i] = f.length();
				} else {
					row[i] = null;
				}
			}
			cursor.addRow(row);
			return cursor;
		} catch (FileNotFoundException e) {
			return null;
		}
	}

	@Override
	public Uri insert(Uri uri, ContentValues values) {
		return null;
	}

	@Override
	public int delete(Uri uri, String selection, String[] selectionArgs) {
		return 0;
	}

	@Override
	public int update(Uri uri, ContentValues values, String selection, String[] selectionArgs) {
		return 0;
	}
}
