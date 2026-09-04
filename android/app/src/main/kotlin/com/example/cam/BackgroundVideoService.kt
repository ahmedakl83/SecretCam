package com.example.cam

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.media.MediaRecorder
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import androidx.camera.core.CameraSelector
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.camera.video.*
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import androidx.lifecycle.LifecycleService
import java.io.File
import java.text.SimpleDateFormat
import java.util.*
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors

class BackgroundVideoService : LifecycleService() {

    private var recording: Recording? = null
    private lateinit var videoCapture: VideoCapture<Recorder>
    private lateinit var cameraExecutor: ExecutorService
    private var wakeLock: PowerManager.WakeLock? = null
    private lateinit var audioManager: AudioManager
    
    private var maxDurationMs: Long = 0
    private var splitIntervalMs: Long = 15 * 60 * 1000
    private var cameraFacing: Int = 0
    private var videoQuality: String = "HIGHEST"
    private var mainTimer: Timer? = null
    private var segmentHandler = android.os.Handler(android.os.Looper.getMainLooper())

    companion object {
        var isRecordingActive = false
        var isSecureModeActive = false
        var taskStartTime: Long = 0
        var taskDuration: Long = 0
        var lastCameraFacing: Int = 0
    }

    override fun onCreate() {
        super.onCreate()
        isRecordingActive = false
        isSecureModeActive = false
        cameraExecutor = Executors.newSingleThreadExecutor()
        audioManager = getSystemService(Context.AUDIO_SERVICE) as AudioManager
        val powerManager = getSystemService(Context.POWER_SERVICE) as PowerManager
        wakeLock = powerManager.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "Cam:RecordingWakeLock")
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        super.onStartCommand(intent, flags, startId)
        
        val action = intent?.action
        if (action == "START_RECORDING") {
            if (isRecordingActive) return START_NOT_STICKY

            cameraFacing = intent.getIntExtra("camera_facing", 0)
            maxDurationMs = intent.getLongExtra("duration_ms", 0L)
            videoQuality = intent.getStringExtra("video_quality") ?: "HIGHEST"
            
            isRecordingActive = true
            taskStartTime = System.currentTimeMillis()
            taskDuration = maxDurationMs
            lastCameraFacing = cameraFacing
            
            if (wakeLock?.isHeld == false) {
                wakeLock?.acquire(if (maxDurationMs > 0) maxDurationMs + 120000 else 24 * 3600000L)
            }
            
            requestAudioFocus()
            startForegroundService()
            setupCameraAndStart()
            startTaskTimer()
            
        } else if (action == "STOP_RECORDING") {
            stopEverything()
        }

        return START_NOT_STICKY
    }

    private fun requestAudioFocus() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val focusRequest = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_MAY_DUCK)
                .setAudioAttributes(AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_ASSISTANCE_ACCESSIBILITY)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                    .build())
                .setAcceptsDelayedFocusGain(true)
                .setOnAudioFocusChangeListener { /* Ignore or handle if needed */ }
                .build()
            audioManager.requestAudioFocus(focusRequest)
        } else {
            @Suppress("DEPRECATION")
            audioManager.requestAudioFocus(null, AudioManager.STREAM_MUSIC, AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_MAY_DUCK)
        }
    }

    private fun startForegroundService() {
        val channelId = "background_video_service"
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(channelId, "Secret Recording Service", NotificationManager.IMPORTANCE_HIGH)
            channel.description = "Ensures continuous recording even during calls"
            val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            manager.createNotificationChannel(channel)
        }

        val notification: Notification = NotificationCompat.Builder(this, channelId)
            .setContentTitle("Continuous Recorder Active")
            .setContentText("Monitoring Audio + Video in high priority mode...")
            .setSmallIcon(android.R.drawable.ic_menu_camera)
            .setOngoing(true)
            .setPriority(NotificationCompat.PRIORITY_MAX)
            .setForegroundServiceBehavior(NotificationCompat.FOREGROUND_SERVICE_IMMEDIATE)
            .build()

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(1, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_CAMERA or ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE)
        } else {
            startForeground(1, notification)
        }
    }

    private fun setupCameraAndStart() {
        val cameraProviderFuture = ProcessCameraProvider.getInstance(this)
        cameraProviderFuture.addListener({
            val cameraProvider = cameraProviderFuture.get()
            val selector = if (cameraFacing == 1) CameraSelector.DEFAULT_FRONT_CAMERA else CameraSelector.DEFAULT_BACK_CAMERA

            val qualitySelector = when (videoQuality) {
                "UHD" -> QualitySelector.from(Quality.UHD, FallbackStrategy.lowerQualityOrHigherThan(Quality.UHD))
                "FHD" -> QualitySelector.from(Quality.FHD, FallbackStrategy.lowerQualityOrHigherThan(Quality.FHD))
                "HD" -> QualitySelector.from(Quality.HD, FallbackStrategy.lowerQualityOrHigherThan(Quality.HD))
                "SD" -> QualitySelector.from(Quality.SD, FallbackStrategy.lowerQualityOrHigherThan(Quality.SD))
                "LOW" -> QualitySelector.from(Quality.LOWEST, FallbackStrategy.lowerQualityOrHigherThan(Quality.LOWEST))
                else -> QualitySelector.from(Quality.HIGHEST, FallbackStrategy.higherQualityOrLowerThan(Quality.HIGHEST))
            }

            // Using CAMCORDER audio source for better priority and video sync
            val recorder = Recorder.Builder()
                .setQualitySelector(qualitySelector)
                .build()
            
            videoCapture = VideoCapture.withOutput(recorder)

            try {
                cameraProvider.unbindAll()
                cameraProvider.bindToLifecycle(this, selector, videoCapture)
                startNewSegment()
            } catch (exc: Exception) {
                stopEverything()
            }
        }, ContextCompat.getMainExecutor(this))
    }

    private fun startNewSegment() {
        if (!isRecordingActive) return

        val name = "Rec_" + SimpleDateFormat("yyyyMMdd_HHmmss", Locale.US).format(Date())
        val moviesDir = File(getExternalFilesDir(null), "Movies")
        if (!moviesDir.exists()) moviesDir.mkdirs()
        val outputFile = File(moviesDir, "$name.mp4")

        val outputOptions = FileOutputOptions.Builder(outputFile).build()
        
        recording = videoCapture.output.prepareRecording(this, outputOptions)
            .withAudioEnabled()
            .start(ContextCompat.getMainExecutor(this)) { event ->
                if (event is VideoRecordEvent.Finalize) {
                    if (isRecordingActive) {
                        // Handle potential restarts here if needed
                    }
                }
            }
        
        // Split management
        segmentHandler.removeCallbacksAndMessages(null)
        segmentHandler.postDelayed({
            if (isRecordingActive) {
                recording?.stop()
                startNewSegment()
            }
        }, splitIntervalMs)
    }

    private fun startTaskTimer() {
        if (maxDurationMs <= 0) return
        mainTimer?.cancel()
        mainTimer = Timer()
        mainTimer?.schedule(object : TimerTask() {
            override fun run() {
                stopEverything()
            }
        }, maxDurationMs)
    }

    private fun stopEverything() {
        isRecordingActive = false
        isSecureModeActive = false
        mainTimer?.cancel()
        mainTimer = null
        segmentHandler.removeCallbacksAndMessages(null)
        recording?.stop()
        recording = null
        if (wakeLock?.isHeld == true) wakeLock?.release()
        stopSelf()
    }

    override fun onDestroy() {
        super.onDestroy()
        stopEverything()
        cameraExecutor.shutdown()
    }

    override fun onBind(intent: Intent): IBinder? {
        super.onBind(intent); return null
    }
}
