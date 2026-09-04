package com.example.cam

import android.app.Activity
import android.content.Intent
import android.media.RingtoneManager
import android.net.Uri
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity: FlutterActivity() {
    private val CHANNEL = "com.example.cam/background_video"
    private var pendingResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "startRecording" -> {
                    val intent = Intent(this, BackgroundVideoService::class.java).apply {
                        action = "START_RECORDING"
                        putExtra("camera_facing", call.argument<Int>("camera_facing") ?: 0)
                        putExtra("duration_ms", (call.argument<Int>("durationMs") ?: 0).toLong())
                        putExtra("video_quality", call.argument<String>("video_quality") ?: "HIGHEST")
                        putExtra("motion_detection", call.argument<Boolean>("motionDetection") ?: false)
                        putExtra("voice_detection", call.argument<Boolean>("voiceDetection") ?: false)
                        putExtra("alarm_on_motion", call.argument<Boolean>("alarmOnMotion") ?: false)
                        putExtra("motion_sensitivity", call.argument<Double>("motionSensitivity") ?: 0.5)
                        putExtra("secure_me_only", call.argument<Boolean>("secureMeOnly") ?: false)
                        putExtra("alarm_uri", call.argument<String>("alarm_uri"))
                    }
                    startService(intent)
                    result.success(null)
                }
                "stopRecording" -> {
                    val intent = Intent(this, BackgroundVideoService::class.java).apply {
                        action = "STOP_RECORDING"
                    }
                    startService(intent)
                    result.success(null)
                }
                "getStatus" -> {
                    val status = mapOf(
                        "isRecording" to BackgroundVideoService.isRecordingActive,
                        "isSecureMode" to BackgroundVideoService.isSecureModeActive,
                        "startTime" to BackgroundVideoService.taskStartTime,
                        "duration" to BackgroundVideoService.taskDuration,
                        "cameraFacing" to BackgroundVideoService.lastCameraFacing
                    )
                    result.success(status)
                }
                "pickRingtone" -> {
                    pendingResult = result
                    val intent = Intent(RingtoneManager.ACTION_RINGTONE_PICKER).apply {
                        putExtra(RingtoneManager.EXTRA_RINGTONE_TYPE, RingtoneManager.TYPE_ALARM)
                        putExtra(RingtoneManager.EXTRA_RINGTONE_TITLE, "Select Alarm Sound")
                        putExtra(RingtoneManager.EXTRA_RINGTONE_EXISTING_URI, null as Uri?)
                    }
                    startActivityForResult(intent, 999)
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == 999 && resultCode == Activity.RESULT_OK) {
            val uri = data?.getParcelableExtra<Uri>(RingtoneManager.EXTRA_RINGTONE_PICKED_URI)
            pendingResult?.success(uri?.toString())
        } else if (requestCode == 999) {
            pendingResult?.success(null)
        }
        pendingResult = null
    }
}
