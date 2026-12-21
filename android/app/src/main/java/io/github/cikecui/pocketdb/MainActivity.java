package io.github.cikecui.pocketdb;

import android.content.Intent;
import android.net.Uri;

import java.io.File;
import java.io.FileInputStream;
import java.io.IOException;
import java.io.OutputStream;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

import io.flutter.embedding.android.FlutterActivity;
import io.flutter.embedding.engine.FlutterEngine;
import io.flutter.plugin.common.MethodChannel;

public class MainActivity extends FlutterActivity {
    private static final int SAVE_DOCUMENT = 401;
    private final ExecutorService io = Executors.newSingleThreadExecutor();
    private MethodChannel.Result pending;
    private File source;

    @Override
    public void configureFlutterEngine(FlutterEngine engine) {
        super.configureFlutterEngine(engine);
        new MethodChannel(engine.getDartExecutor().getBinaryMessenger(),
                "io.github.cikecui.pocketdb/export").setMethodCallHandler((call, result) -> {
            if (pending != null) {
                result.error("BUSY", "Save already pending", null);
                return;
            }
            try {
                if (call.method.equals("newFile")) {
                    source = File.createTempFile("pocketdb-", ".part", getCacheDir());
                    result.success(source.getAbsolutePath());
                } else if (call.method.equals("save")) {
                    String path = call.argument("path");
                    String type = call.argument("type");
                    String name = call.argument("name");
                    if (source == null || !source.getAbsolutePath().equals(path)) {
                        result.error("FILE", "Invalid export", null);
                        return;
                    }
                    Intent intent = new Intent(Intent.ACTION_CREATE_DOCUMENT);
                    intent.addCategory(Intent.CATEGORY_OPENABLE);
                    intent.setType(type);
                    intent.putExtra(Intent.EXTRA_TITLE, name);
                    pending = result;
                    startActivityForResult(intent, SAVE_DOCUMENT);
                } else {
                    result.notImplemented();
                }
            } catch (IOException | RuntimeException failure) {
                pending = null;
                result.error("SAVE", "Cannot open document picker", null);
            }
        });
    }

    @Override
    protected void onActivityResult(int request, int code, Intent data) {
        if (request != SAVE_DOCUMENT || pending == null) {
            super.onActivityResult(request, code, data);
            return;
        }
        MethodChannel.Result reply = pending;
        pending = null;
        Uri uri = data == null ? null : data.getData();
        if (code != RESULT_OK || uri == null) {
            reply.success(false);
            return;
        }
        File input = source;
        io.execute(() -> {
            try (FileInputStream file = new FileInputStream(input);
                 OutputStream out = getContentResolver().openOutputStream(uri, "wt")) {
                if (out == null) throw new IOException();
                byte[] buffer = new byte[65536];
                for (int size; (size = file.read(buffer)) != -1;) {
                    out.write(buffer, 0, size);
                }
            } catch (IOException | RuntimeException failure) {
                runOnUiThread(() -> reply.error("EXPORT", "Cannot write document", null));
                return;
            }
            runOnUiThread(() -> reply.success(true));
        });
    }

    @Override
    protected void onDestroy() {
        io.shutdown();
        super.onDestroy();
    }
}
