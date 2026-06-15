package com.example.cam

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioRecord
import android.media.MediaPlayer
import android.media.MediaScannerConnection
import android.media.MediaRecorder
import android.media.RingtoneManager
import android.net.Uri
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import androidx.camera.core.CameraSelector
import androidx.camera.core.ImageAnalysis
import androidx.camera.core.ImageProxy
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
import kotlin.math.abs

class BackgroundVideoService : LifecycleService() {

    private var recording: Recording? = null
    private lateinit var videoCapture: VideoCapture<Recorder>
    private lateinit var cameraExecutor: ExecutorService
    private var wakeLock: PowerManager.WakeLock? = null
    
    private var isMotionDetectionEnabled = false
    private var isVoiceDetectionEnabled = false
    private var isAlarmOnMotionEnabled = false
    private var motionSensitivity = 0.5
    private var isSecureMeOnly = false
    private var lastFrame: ByteArray? = null
    private var lastMotionTime: Long = 0
    private var lastVoiceTime: Long = 0
    
    private var maxDurationMs: Long = 0
    private var currentRecordedDurationMs: Long = 0
    private var isLogicRunning = false
    private var cameraFacing: Int = 0

    private var audioRecord: AudioRecord? = null
    private var isAudioMonitoring = false
    private var alarmUriString: String? = null
    private var mediaPlayer: MediaPlayer? = null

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
            cameraFacing = intent.getIntExtra("camera_facing", 0)
            maxDurationMs = intent.getLongExtra("duration_ms", 0L)
            isMotionDetectionEnabled = intent.getBooleanExtra("motion_detection", false)
            isVoiceDetectionEnabled = intent.getBooleanExtra("voice_detection", false)
            isAlarmOnMotionEnabled = intent.getBooleanExtra("alarm_on_motion", false)
            motionSensitivity = intent.getDoubleExtra("motion_sensitivity", 0.5)
            isSecureMeOnly = intent.getBooleanExtra("secure_me_only", false)
            alarmUriString = intent.getStringExtra("alarm_uri")
            
            isLogicRunning = true
            if (isSecureMeOnly) isSecureModeActive = true else isRecordingActive = true
            taskStartTime = System.currentTimeMillis()
            taskDuration = maxDurationMs
            lastCameraFacing = cameraFacing
            
            wakeLock?.acquire(if (maxDurationMs > 0) maxDurationMs + 60000 else 3600000)
            startForegroundService()
            setupCamera()
            if (isVoiceDetectionEnabled) startVoiceMonitoring()
            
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
            .setContentTitle(if (isSecureMeOnly) "Security Active" else "Cam Recorder Active")
            .setContentText("Monitoring sensors...")
            .setSmallIcon(android.R.drawable.ic_menu_camera)
            .setOngoing(true)
            .build()

        startForeground(1, notification)
    }

    private fun setupCamera() {
        val cameraProviderFuture = ProcessCameraProvider.getInstance(this)
        cameraProviderFuture.addListener({
            val cameraProvider = cameraProviderFuture.get()
            val selector = if (cameraFacing == 1) CameraSelector.DEFAULT_FRONT_CAMERA else CameraSelector.DEFAULT_BACK_CAMERA

            val imageAnalysis = ImageAnalysis.Builder()
                .setBackpressureStrategy(ImageAnalysis.STRATEGY_KEEP_ONLY_LATEST)
                .build()

            imageAnalysis.setAnalyzer(cameraExecutor) { imageProxy ->
                analyzeFrame(imageProxy)
            }

            val recorder = Recorder.Builder()
                .setQualitySelector(QualitySelector.from(Quality.HIGHEST))
                .build()
            videoCapture = VideoCapture.withOutput(recorder)

            try {
                cameraProvider.unbindAll()
                if (isSecureMeOnly) {
                    cameraProvider.bindToLifecycle(this, selector, imageAnalysis)
                } else {
                    cameraProvider.bindToLifecycle(this, selector, videoCapture, imageAnalysis)
                }
            } catch (exc: Exception) {
                stopEverything()
            }
        }, ContextCompat.getMainExecutor(this))
    }

    private fun analyzeFrame(imageProxy: ImageProxy) {
        if (!isLogicRunning) {
            imageProxy.close()
            return
        }

        val plane = imageProxy.planes[0]
        val buffer = plane.buffer
        val data = ByteArray(buffer.remaining())
        buffer.get(data)

        var motionDetected = false
        if (lastFrame != null && data.size == lastFrame!!.size) {
            var diff = 0
            val skip = 20
            for (i in 0 until data.size step skip) {
                if (abs((data[i].toInt() and 0xFF) - (lastFrame!![i].toInt() and 0xFF)) > 35) diff++
            }
            val threshold = (data.size / skip * (0.1 - (motionSensitivity * 0.09))).toInt()
            if (diff > threshold) {
                motionDetected = true
                lastMotionTime = System.currentTimeMillis()
            }
        }
        lastFrame = data
        imageProxy.close()

        if (motionDetected && isAlarmOnMotionEnabled) triggerAlarm()

        handleTriggerStates(motionDetected || (System.currentTimeMillis() - lastVoiceTime < 2000))
    }

    private fun handleTriggerStates(triggered: Boolean) {
        if (isSecureMeOnly) return

        val shouldRecord = if (isMotionDetectionEnabled || isVoiceDetectionEnabled) triggered else true

        if (shouldRecord && recording == null) {
            startActualRecording()
        } else if (!shouldRecord && recording != null) {
            // Keep recording for 2 seconds after last trigger to avoid choppy video
            if (System.currentTimeMillis() - lastMotionTime > 2000 && System.currentTimeMillis() - lastVoiceTime > 2000) {
                stopActualRecording()
            }
        }
    }

    private fun startActualRecording() {
        val name = "Rec_" + SimpleDateFormat("yyyyMMdd_HHmmss", Locale.US).format(Date())
        val moviesDir = File(getExternalFilesDir(null), "Movies")
        if (!moviesDir.exists()) moviesDir.mkdirs()
        val outputFile = File(moviesDir, "$name.mp4")

        val outputOptions = FileOutputOptions.Builder(outputFile).build()
        recording = videoCapture.output.prepareRecording(this, outputOptions)
            .withAudioEnabled()
            .start(ContextCompat.getMainExecutor(this)) { event ->
                if (event is VideoRecordEvent.Finalize) {
                    if (!event.hasError()) {
                        // Success
                    }
                }
            }
    }

    private fun stopActualRecording() {
        recording?.stop()
        recording = null
    }

    private fun startVoiceMonitoring() {
        isAudioMonitoring = true
        Thread {
            val bufferSize = AudioRecord.getMinBufferSize(44100, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT)
            audioRecord = AudioRecord(MediaRecorder.AudioSource.MIC, 44100, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT, bufferSize)
            audioRecord?.startRecording()
            val buffer = ShortArray(bufferSize)
            while (isAudioMonitoring) {
                val read = audioRecord?.read(buffer, 0, bufferSize) ?: 0
                var max = 0
                for (i in 0 until read) {
                    val s = abs(buffer[i].toInt())
                    if (s > max) max = s
                }
                if (max > 3000) { // Voice threshold
                    lastVoiceTime = System.currentTimeMillis()
                }
                Thread.sleep(100)
            }
        }.start()
    }

    private fun triggerAlarm() {
        if (System.currentTimeMillis() - lastMotionTime > 5000) return // Throttling logic fix
        
        try {
            if (mediaPlayer?.isPlaying == true) return

            val am = getSystemService(Context.AUDIO_SERVICE) as AudioManager
            am.setStreamVolume(AudioManager.STREAM_ALARM, am.getStreamMaxVolume(AudioManager.STREAM_ALARM), 0)

            mediaPlayer = MediaPlayer().apply {
                setAudioStreamType(AudioManager.STREAM_ALARM)
                if (alarmUriString != null) {
                    setDataSource(applicationContext, Uri.parse(alarmUriString))
                } else {
                    val notification = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM)
                    setDataSource(applicationContext, notification)
                }
                prepare()
                start()
            }

            android.os.Handler(android.os.Looper.getMainLooper()).postDelayed({
                mediaPlayer?.stop()
                mediaPlayer?.release()
                mediaPlayer = null
            }, 5000)
        } catch (e: Exception) {
            e.printStackTrace()
        }
    }

    private fun stopEverything() {
        isLogicRunning = false
        isAudioMonitoring = false
        audioRecord?.stop()
        audioRecord?.release()
        audioRecord = null
        stopActualRecording()
        isRecordingActive = false
        isSecureModeActive = false
        stopSelf()
    }

    override fun onDestroy() {
        super.onDestroy()
        stopEverything()
        cameraExecutor.shutdown()
        if (wakeLock?.isHeld == true) wakeLock?.release()
    }

    override fun onBind(intent: Intent): IBinder? {
        super.onBind(intent); return null
    }
}
