package com.example.cam

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.media.AudioManager
import android.media.MediaPlayer
import android.net.Uri
import android.media.RingtoneManager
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
    
    private var maxDurationMs: Long = 0
    private var splitIntervalMs: Long = 15 * 60 * 1000
    private var cameraFacing: Int = 0
    private var timer: Timer? = null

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
            splitIntervalMs = 15 * 60 * 1000
            
            isRecordingActive = true
            taskStartTime = System.currentTimeMillis()
            taskDuration = maxDurationMs
            lastCameraFacing = cameraFacing
            
            if (wakeLock?.isHeld == false) {
                wakeLock?.acquire(if (maxDurationMs > 0) maxDurationMs + 60000 else 24 * 3600000L)
            }
            
            startForegroundService()
            setupCameraAndStart()
            startTaskTimer()
            
        } else if (action == "STOP_RECORDING") {
            stopEverything()
        }

        return START_NOT_STICKY
    }

    private fun startForegroundService() {
        val channelId = "background_video_service"
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(channelId, "Security Service", NotificationManager.IMPORTANCE_LOW)
            val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            manager.createNotificationChannel(channel)
        }

        val notification: Notification = NotificationCompat.Builder(this, channelId)
            .setContentTitle("Secret Recorder Active")
            .setContentText("Recording in progress (Audio + Video)...")
            .setSmallIcon(android.R.drawable.ic_menu_camera)
            .setOngoing(true)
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

            val recorder = Recorder.Builder()
                .setQualitySelector(QualitySelector.from(Quality.HIGHEST))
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
                        // If we are still supposed to be recording, start next segment
                        // This handles the 15m split naturally
                    }
                }
            }
        
        // Auto-split logic: Stop current after 15m to trigger next
        android.os.Handler(android.os.Looper.getMainLooper()).postDelayed({
            if (isRecordingActive) {
                recording?.stop()
                startNewSegment()
            }
        }, splitIntervalMs)
    }

    private fun startTaskTimer() {
        if (maxDurationMs <= 0) return
        timer = Timer()
        timer?.schedule(object : TimerTask() {
            override fun run() {
                stopEverything()
            }
        }, maxDurationMs)
    }

    private fun stopEverything() {
        isRecordingActive = false
        isSecureModeActive = false
        timer?.cancel()
        timer = null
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
