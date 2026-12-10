package com.example.glm_measure;

import android.content.Context;
import android.content.Intent;
import java.io.InputStream;
import java.io.OutputStream;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import android.os.Handler;
import android.os.Looper;
import android.print.PrintAttributes;
import android.print.PrintManager;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import io.flutter.embedding.android.FlutterActivity;
import io.flutter.embedding.engine.FlutterEngine;
import io.flutter.plugin.common.MethodChannel;

public class MainActivity extends FlutterActivity {
    private WebView printView;
    private MethodChannel.Result backupResult;
    private String backupPath;
    private final ExecutorService backupExecutor = Executors.newSingleThreadExecutor();
    private final Handler mainHandler = new Handler(Looper.getMainLooper());

    @Override
    public void configureFlutterEngine(FlutterEngine engine) {
        super.configureFlutterEngine(engine);
        new MethodChannel(engine.getDartExecutor().getBinaryMessenger(), "glm_measure/backup")
            .setMethodCallHandler((call, result) -> {
                boolean export = "export".equals(call.method);
                if (!export && !"import".equals(call.method)) { result.notImplemented(); return; }
                if (backupResult != null) { result.error("busy", "Backup already open", null); return; }
                backupPath = call.arguments();
                backupResult = result;
                Intent intent = new Intent(export ? Intent.ACTION_CREATE_DOCUMENT : Intent.ACTION_OPEN_DOCUMENT);
                intent.addCategory(Intent.CATEGORY_OPENABLE);
                intent.setType("application/json");
                if (export) intent.putExtra(Intent.EXTRA_TITLE, "sendme-backup.json");
                try { startActivityForResult(intent, export ? 701 : 702); }
                catch (RuntimeException e) { backupResult = null; result.error("picker", e.getMessage(), null); }
            });
        new MethodChannel(engine.getDartExecutor().getBinaryMessenger(), "glm_measure/report")
            .setMethodCallHandler((call, result) -> {
                if (!"print".equals(call.method)) {
                    result.notImplemented();
                    return;
                }
                String title = call.argument("title");
                String html = call.argument("html");
                if (title == null || html == null || isFinishing()) {
                    result.error("unavailable", "Print preview unavailable", null);
                    return;
                }
                if (printView != null) printView.destroy();
                printView = new WebView(this);
                printView.getSettings().setBlockNetworkLoads(true);
                printView.getSettings().setAllowFileAccess(false);
                printView.getSettings().setAllowContentAccess(false);
                printView.setWebViewClient(new WebViewClient() {
                    private boolean opened;
                    @Override
                    public void onPageFinished(WebView view, String url) {
                        if (opened || view != printView) return;
                        opened = true;
                        try {
                            PrintManager manager = (PrintManager) getSystemService(Context.PRINT_SERVICE);
                            manager.print(title, view.createPrintDocumentAdapter(title),
                                new PrintAttributes.Builder().setMediaSize(PrintAttributes.MediaSize.ISO_A4).build());
                            result.success(null);
                        } catch (RuntimeException e) {
                            result.error("print_error", "Could not open Android print preview", null);
                        }
                    }
                });
                printView.loadDataWithBaseURL(null, html, "text/html", "UTF-8", null);
            });
    }

    @Override
    public void onActivityResult(int requestCode, int resultCode, Intent data) {
        super.onActivityResult(requestCode, resultCode, data);
        if ((requestCode != 701 && requestCode != 702) || backupResult == null) return;
        MethodChannel.Result result = backupResult;
        String path = backupPath;
        backupResult = null;
        if (resultCode != RESULT_OK || data == null || data.getData() == null) { result.success(false); return; }
        backupExecutor.execute(() -> {
            try (InputStream input = requestCode == 701 ? new FileInputStream(path) : getContentResolver().openInputStream(data.getData());
                 OutputStream output = requestCode == 701 ? getContentResolver().openOutputStream(data.getData(), "wt") : new FileOutputStream(path)) {
                if (input == null || output == null) throw new java.io.IOException("File unavailable");
                byte[] buffer = new byte[65536];
                int length;
                while ((length = input.read(buffer)) != -1) output.write(buffer, 0, length);
                output.flush();
                mainHandler.post(() -> result.success(true));
            } catch (Exception e) {
                mainHandler.post(() -> result.error("backup", e.getMessage(), null));
            }
        });
    }

    @Override
    protected void onDestroy() {
        backupExecutor.shutdownNow();
        if (printView != null) {
            printView.destroy();
            printView = null;
        }
        super.onDestroy();
    }
}
