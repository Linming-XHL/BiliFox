package io.github.linming_xhl.bilifox

import android.content.res.Configuration
import android.os.Build
import android.os.Bundle
import android.view.WindowManager.LayoutParams
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import kotlin.math.abs

class MainActivity : AudioServiceActivity() {
    private var videoDisplayChannel: MethodChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        videoDisplayChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "io.github.linming_xhl.bilifox/video_display",
        ).also { channel ->
            channel.setMethodCallHandler { call, result ->
                if (call.method == "setVideoRefreshRate") {
                    setVideoRefreshRate((call.arguments as? Number)?.toFloat() ?: 0f)
                    result.success(null)
                } else {
                    result.notImplemented()
                }
            }
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        videoDisplayChannel?.setMethodCallHandler(null)
        videoDisplayChannel = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    @Suppress("DEPRECATION")
    private fun setVideoRefreshRate(fps: Float) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return
        val display = windowManager.defaultDisplay
        val currentMode = display.mode
        val supportedRates = display.supportedModes
            .filter {
                it.physicalWidth == currentMode.physicalWidth &&
                    it.physicalHeight == currentMode.physicalHeight &&
                    it.refreshRate > 60f
            }
            .map { it.refreshRate }
        val preferredRate = if (fps > 60f) {
            supportedRates.minByOrNull { abs(it - fps) } ?: 0f
        } else {
            0f
        }
        val attributes = window.attributes
        if (attributes.preferredRefreshRate != preferredRate) {
            attributes.preferredRefreshRate = preferredRate
            window.attributes = attributes
        }
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        if (AndroidHelper.isFoldable) {
            AndroidHelper.ToDart.onConfigurationChanged?.run()
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            window.attributes.layoutInDisplayCutoutMode =
                LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
        }
    }

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        AndroidHelper.ToDart.onUserLeaveHint?.run()
    }

    override fun onPictureInPictureModeChanged(isInPictureInPictureMode: Boolean, newConfig: Configuration?) {
        super.onPictureInPictureModeChanged(isInPictureInPictureMode, newConfig)
        AndroidHelper.isPipMode = isInPictureInPictureMode
    }
}
