package cn.crossdesk.mobile;

import android.app.Activity;
import android.app.Presentation;
import android.content.Context;
import android.graphics.Color;
import android.graphics.Point;
import android.hardware.display.DisplayManager;
import android.os.Build;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.view.Display;
import android.view.Gravity;
import android.view.Surface;
import android.view.SurfaceHolder;
import android.view.SurfaceView;
import android.view.WindowManager;
import android.widget.FrameLayout;

/**
 * XREAL 外接眼镜显示管理器：
 * 监听 USB-C DP Alt Mode 外接屏（如 XREAL One Pro 32:9 超宽模式），
 * 并通过 Presentation 将解码后的远端视频无黑边全屏直出到眼镜端。
 */
final class XrealExternalDisplay {
    /** 外接显示器状态变化回调接口 */
    interface Listener {
        void onExternalDisplayChanged(boolean available, boolean active);
    }

    private final Context appContext;
    private final DisplayManager displayManager;
    private final Listener listener;
    private final Handler mainHandler = new Handler(Looper.getMainLooper());
    private ExternalVideoPresentation presentation;
    private Display activeDisplay;
    private NativeSession activeSession;
    private int videoWidth = 3840;
    private int videoHeight = 1080;
    private int preferredFrameRate = 60;

    /** 系统外接显示设备热插拔监听器 */
    private final DisplayManager.DisplayListener displayListener = new DisplayManager.DisplayListener() {
        @Override public void onDisplayAdded(int displayId) { notifyState(); }
        @Override public void onDisplayRemoved(int displayId) {
            // 若当前正在投射的外接屏被拔出，自动释放 Presentation 并切回手机屏
            if (activeDisplay != null && activeDisplay.getDisplayId() == displayId) {
                detach();
            } else {
                notifyState();
            }
        }
        @Override public void onDisplayChanged(int displayId) {
            // 眼镜切换 16:9 / 32:9 超宽模式时，同步刷新外接屏渲染尺寸
            if (presentation != null && activeDisplay != null && activeDisplay.getDisplayId() == displayId) {
                presentation.fitVideo(videoWidth, videoHeight);
            }
            notifyState();
        }
    };

    XrealExternalDisplay(Context context, Listener listener) {
        this.appContext = context.getApplicationContext();
        this.displayManager = (DisplayManager) appContext.getSystemService(Context.DISPLAY_SERVICE);
        this.listener = listener;
        if (displayManager != null) {
            displayManager.registerDisplayListener(displayListener, mainHandler);
        }
    }

    /** 释放监听器与当前外接屏窗口 */
    void destroy() {
        detach();
        if (displayManager != null) {
            displayManager.unregisterDisplayListener(displayListener);
        }
    }

    /** 查找当前已连接的首个外接演示显示器（如 XREAL One Pro） */
    Display findExternalDisplay() {
        if (displayManager == null) return null;
        Display[] displays = displayManager.getDisplays(DisplayManager.DISPLAY_CATEGORY_PRESENTATION);
        if (displays == null || displays.length == 0) return null;
        return displays[0];
    }

    /** 判断当前是否已接入外接眼镜显示器 */
    boolean hasExternalDisplay() {
        return findExternalDisplay() != null;
    }

    /** 判断当前是否正处于眼镜外接屏输出状态 */
    boolean isActive() {
        return presentation != null && presentation.isShowing();
    }

    /** 获取当前外接屏的长边像素值，用于自动提升远端编码画质 */
    int externalLongEdge() {
        Display display = findExternalDisplay();
        if (display == null) return 0;
        Point size = displaySize(display);
        return Math.max(size.x, size.y);
    }

    /** 判断外接屏是否为超宽比例（如 32:9 / 21:9）或高分辨率宽屏 */
    boolean isUltrawideExternalDisplay() {
        Display display = findExternalDisplay();
        if (display == null) return false;
        Point size = displaySize(display);
        if (size.x <= 0 || size.y <= 0) return false;
        float ratio = (float) Math.max(size.x, size.y) / Math.min(size.x, size.y);
        return Math.max(size.x, size.y) > 2560 || ratio >= 2.2f;
    }

    /** 开启眼镜投屏：将远端视频 Surface 切换到外接眼镜全屏显示 */
    boolean attach(Activity activity, NativeSession session, int width, int height, int frameRate) {
        if (activity == null || session == null) return false;
        Display display = findExternalDisplay();
        if (display == null) return false;
        if (width > 0 && height > 0) {
            videoWidth = width;
            videoHeight = height;
        }
        preferredFrameRate = frameRate > 60 ? frameRate : 0;
        if (presentation != null && activeDisplay != null
                && activeDisplay.getDisplayId() == display.getDisplayId()
                && activeSession == session && presentation.isShowing()) {
            presentation.fitVideo(videoWidth, videoHeight);
            return true;
        }
        detachQuietly();
        activeDisplay = display;
        activeSession = session;
        try {
            presentation = new ExternalVideoPresentation(activity, display, session);
            presentation.show();
            presentation.fitVideo(videoWidth, videoHeight);
            notifyState();
            return true;
        } catch (RuntimeException error) {
            // 若外接屏在创建瞬间断开（含 InvalidDisplayException），安全清理并回退到手机端显示
            detachQuietly();
            notifyState();
            return false;
        }
    }

    /** 关闭眼镜投屏并释放外接屏资源 */
    void detach() {
        boolean wasActive = presentation != null;
        detachQuietly();
        if (wasActive) notifyState();
    }

    /** 远端分辨率变更时（例如切换到 3840x1080 超宽虚拟屏），同步调整外接屏布局 */
    void updateVideoSize(int width, int height) {
        if (width <= 0 || height <= 0) return;
        videoWidth = width;
        videoHeight = height;
        if (presentation != null) {
            presentation.fitVideo(width, height);
        }
    }

    /** 同步更新外接屏目标帧率提示 */
    void setStreamFrameRate(int fps) {
        preferredFrameRate = fps > 60 ? fps : 0;
        if (presentation != null) {
            presentation.applyFrameRate(preferredFrameRate);
        }
    }

    private void detachQuietly() {
        if (presentation != null) {
            try {
                presentation.dismiss();
            } catch (RuntimeException ignored) {
                // 忽略外接屏已断开时的 dismiss 异常
            }
            presentation = null;
        }
        activeDisplay = null;
        activeSession = null;
    }

    private void notifyState() {
        if (listener != null) {
            listener.onExternalDisplayChanged(hasExternalDisplay(), isActive());
        }
    }

    @SuppressWarnings("deprecation")
    private static Point displaySize(Display display) {
        Point size = new Point();
        display.getRealSize(size);
        return size;
    }

    /** 承载外接眼镜全屏视频渲染的 Presentation 窗口 */
    private final class ExternalVideoPresentation extends Presentation implements SurfaceHolder.Callback {
        private final NativeSession session;
        private FrameLayout container;
        private SurfaceView surfaceView;

        ExternalVideoPresentation(Context outerContext, Display display, NativeSession session) {
            super(outerContext, display);
            this.session = session;
        }

        @Override protected void onCreate(Bundle savedInstanceState) {
            super.onCreate(savedInstanceState);
            // 保持外接屏常亮并隐藏系统装饰，实现纯黑无边框沉浸式观看
            if (getWindow() != null) {
                getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
                        | WindowManager.LayoutParams.FLAG_FULLSCREEN);
            }
            container = new FrameLayout(getContext());
            container.setBackgroundColor(Color.BLACK);
            surfaceView = new SurfaceView(getContext());
            surfaceView.getHolder().addCallback(this);
            container.addView(surfaceView, new FrameLayout.LayoutParams(
                    FrameLayout.LayoutParams.MATCH_PARENT,
                    FrameLayout.LayoutParams.MATCH_PARENT,
                    Gravity.CENTER));
            setContentView(container);
            container.addOnLayoutChangeListener((v, l, t, r, b, ol, ot, or, ob) -> {
                if ((r - l) != (or - ol) || (b - t) != (ob - ot)) {
                    fitVideo(videoWidth, videoHeight);
                }
            });
        }

        /** 按视频宽高比居中铺满外接屏（32:9 视频在 XREAL One Pro 32:9 模式下实现无黑边铺满） */
        void fitVideo(int width, int height) {
            if (container == null || surfaceView == null || width <= 0 || height <= 0) return;
            int cw = container.getWidth();
            int ch = container.getHeight();
            if (cw <= 0 || ch <= 0) {
                Point size = displaySize(getDisplay());
                cw = size.x;
                ch = size.y;
            }
            if (cw <= 0 || ch <= 0) return;
            double scale = Math.min((double) cw / width, (double) ch / height);
            int targetW = Math.max(1, (int) Math.round(width * scale));
            int targetH = Math.max(1, (int) Math.round(height * scale));
            FrameLayout.LayoutParams params = new FrameLayout.LayoutParams(targetW, targetH, Gravity.CENTER);
            surfaceView.setLayoutParams(params);
        }

        /** 在 Android 11+ 上向 Surface 透传高刷帧率提示 */
        void applyFrameRate(int fps) {
            if (surfaceView == null) return;
            Surface surface = surfaceView.getHolder().getSurface();
            if (Build.VERSION.SDK_INT >= 30 && surface != null && surface.isValid()) {
                surface.setFrameRate(fps, Surface.FRAME_RATE_COMPATIBILITY_DEFAULT);
            }
        }

        @Override public void surfaceCreated(SurfaceHolder holder) {
            Surface surface = holder.getSurface();
            if (preferredFrameRate != 0) applyFrameRate(preferredFrameRate);
            // 将解码输出直接绑定至外接眼镜屏幕 Surface
            session.surface(surface);
        }

        @Override public void surfaceChanged(SurfaceHolder holder, int format, int width, int height) { }

        @Override public void surfaceDestroyed(SurfaceHolder holder) {
            // 仅在当前仍属于活跃外接会话时解绑，避免误清已切回手机的 Surface
            if (activeSession == session && presentation == this) {
                session.surface(null);
            }
        }
    }
}
