package io.github.lunarjg.podswitch.core

import android.Manifest
import android.annotation.SuppressLint
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.bluetooth.BluetoothA2dp
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothHeadset
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothProfile
import android.bluetooth.le.ScanCallback
import android.bluetooth.le.ScanFilter
import android.bluetooth.le.ScanResult
import android.bluetooth.le.ScanSettings
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.media.AudioManager
import android.media.AudioPlaybackConfiguration
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.SystemClock
import android.provider.Settings
import android.view.KeyEvent
import io.github.lunarjg.podswitch.R
import io.github.lunarjg.podswitch.ble.ProximityParser
import io.github.lunarjg.podswitch.bt.ConnectorChain
import io.github.lunarjg.podswitch.bt.DirectConnector
import io.github.lunarjg.podswitch.bt.ShizukuBridge
import io.github.lunarjg.podswitch.bt.ShizukuConnector
import io.github.lunarjg.podswitch.ui.MainActivity
import java.util.concurrent.Executors

/**
 * Foreground service that watches the AirPods' BLE advertisements and the phone's audio activity,
 * and connects or releases the AirPods according to [SwitchPolicy].
 */
@SuppressLint("MissingPermission")
class PodSwitchService : Service() {

    private lateinit var prefs: Prefs
    private lateinit var audio: AudioManager
    private lateinit var notifications: NotificationManager
    private var adapter: BluetoothAdapter? = null

    private val main = Handler(Looper.getMainLooper())
    private val worker = Executors.newSingleThreadExecutor()
    private val policy = SwitchPolicy { System.currentTimeMillis() }
    private lateinit var connectors: ConnectorChain

    private var a2dp: BluetoothProfile? = null
    private var headset: BluetoothProfile? = null

    private var started = false
    private var scanning = false
    private var lastScanStartAt = 0L
    private var screenOn = true
    private var musicActive = false
    private var pausedForSwitch = false
    private var lastNotificationKey = ""

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        prefs = Prefs(this)
        audio = getSystemService(AudioManager::class.java)
        notifications = getSystemService(NotificationManager::class.java)
        adapter = getSystemService(BluetoothManager::class.java)?.adapter
        createChannels()

        try {
            startForeground(NOTIFICATION_ID, buildNotification(), ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE)
        } catch (e: Exception) {
            EventLog.add("서비스를 시작할 수 없음: ${e.message}")
            stopSelf()
            return
        }
        if (!hasPermissions(this) || adapter == null) {
            EventLog.add("블루투스 권한이 없어 서비스를 멈춤")
            stopSelf()
            return
        }

        connectors = ConnectorChain(
            listOf(
                ShizukuConnector(),
                DirectConnector(::deviceFor) { listOfNotNull(a2dp, headset) },
            )
        )
        started = true
        PodState.serviceRunning = true
        openProfileProxies()
        registerReceivers()
        registerAudioCallbacks()
        startScan()
        main.postDelayed(tick, TICK_MS)
        EventLog.add("서비스 시작")
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (!started) return START_NOT_STICKY
        when (intent?.action) {
            ACTION_CONNECT -> {
                policy.onManualConnect()
                connectNow("수동 연결", resumePlayback = false)
            }
            ACTION_RELEASE -> {
                policy.onManualRelease()
                releaseNow("수동 놓아주기")
            }
            ACTION_REFRESH -> refreshConnection()
            ACTION_STOP -> {
                prefs.serviceEnabled = false
                stopSelf()
            }
        }
        return START_STICKY
    }

    override fun onDestroy() {
        if (started) {
            main.removeCallbacksAndMessages(null)
            stopScan()
            runCatching { unregisterReceiver(receiver) }
            runCatching { audio.unregisterAudioPlaybackCallback(playbackCallback) }
            runCatching { audio.removeOnModeChangedListener(modeListener) }
            a2dp?.let { adapter?.closeProfileProxy(BluetoothProfile.A2DP, it) }
            headset?.let { adapter?.closeProfileProxy(BluetoothProfile.HEADSET, it) }
            EventLog.add("서비스 종료")
        }
        worker.shutdown()
        PodState.serviceRunning = false
        PodState.scanning = false
        super.onDestroy()
    }

    // region Bluetooth connection state

    private val profileListener = object : BluetoothProfile.ServiceListener {
        override fun onServiceConnected(profile: Int, proxy: BluetoothProfile) {
            when (profile) {
                BluetoothProfile.A2DP -> a2dp = proxy
                BluetoothProfile.HEADSET -> headset = proxy
            }
            refreshConnection()
        }

        override fun onServiceDisconnected(profile: Int) {
            when (profile) {
                BluetoothProfile.A2DP -> a2dp = null
                BluetoothProfile.HEADSET -> headset = null
            }
        }
    }

    private fun openProfileProxies() {
        adapter?.getProfileProxy(this, profileListener, BluetoothProfile.A2DP)
        adapter?.getProfileProxy(this, profileListener, BluetoothProfile.HEADSET)
    }

    private fun deviceFor(address: String): BluetoothDevice? =
        runCatching { adapter?.getRemoteDevice(address) }.getOrNull()

    private fun refreshConnection() {
        val address = prefs.deviceAddress
        val isConnected = address != null && listOfNotNull(a2dp, headset).any { proxy ->
            runCatching { proxy.connectedDevices.any { it.address == address } }.getOrDefault(false)
        }
        if (isConnected == policy.connected) return

        policy.onConnectionChanged(isConnected)
        PodState.connected = isConnected
        EventLog.add(if (isConnected) "AirPods 연결됨" else "AirPods 연결 끊김")
        if (isConnected && pausedForSwitch) {
            // Give A2DP a moment to become the active output before resuming.
            main.postDelayed({ resumeIfPaused() }, RESUME_DELAY_MS)
        }
        updateNotification(force = true)
    }

    // endregion

    // region Receivers

    private val receiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            when (intent.action) {
                BluetoothA2dp.ACTION_CONNECTION_STATE_CHANGED,
                BluetoothHeadset.ACTION_CONNECTION_STATE_CHANGED -> {
                    refreshConnection()
                    main.postDelayed({ refreshConnection() }, 500)
                }
                BluetoothAdapter.ACTION_STATE_CHANGED -> {
                    when (intent.getIntExtra(BluetoothAdapter.EXTRA_STATE, BluetoothAdapter.ERROR)) {
                        BluetoothAdapter.STATE_ON -> startScan()
                        BluetoothAdapter.STATE_TURNING_OFF, BluetoothAdapter.STATE_OFF -> stopScan()
                    }
                }
                Intent.ACTION_SCREEN_ON -> {
                    screenOn = true
                    restartScan()
                }
                Intent.ACTION_SCREEN_OFF -> {
                    screenOn = false
                    restartScan()
                }
            }
        }
    }

    private fun registerReceivers() {
        val filter = IntentFilter().apply {
            addAction(BluetoothA2dp.ACTION_CONNECTION_STATE_CHANGED)
            addAction(BluetoothHeadset.ACTION_CONNECTION_STATE_CHANGED)
            addAction(BluetoothAdapter.ACTION_STATE_CHANGED)
            addAction(Intent.ACTION_SCREEN_ON)
            addAction(Intent.ACTION_SCREEN_OFF)
        }
        if (Build.VERSION.SDK_INT >= 33) {
            registerReceiver(receiver, filter, Context.RECEIVER_EXPORTED)
        } else {
            registerReceiver(receiver, filter)
        }
    }

    // endregion

    // region Phone audio

    private val playbackCallback = object : AudioManager.AudioPlaybackCallback() {
        override fun onPlaybackConfigChanged(configs: MutableList<AudioPlaybackConfiguration>) {
            checkMusic()
        }
    }

    private val modeListener = AudioManager.OnModeChangedListener { mode ->
        main.post {
            if (mode == AudioManager.MODE_RINGTONE || mode == AudioManager.MODE_IN_CALL ||
                mode == AudioManager.MODE_IN_COMMUNICATION
            ) {
                handle(policy.onIncomingCall(prefs.policyConfig()))
            }
        }
    }

    private fun registerAudioCallbacks() {
        audio.registerAudioPlaybackCallback(playbackCallback, main)
        audio.addOnModeChangedListener(mainExecutor, modeListener)
        musicActive = audio.isMusicActive
    }

    private fun checkMusic() {
        val active = audio.isMusicActive
        if (active && !musicActive && !pausedForSwitch) {
            musicActive = true
            handle(policy.onPhonePlaybackStarted(prefs.policyConfig()))
        }
        musicActive = active
    }

    private fun sendMediaKey(code: Int) {
        audio.dispatchMediaKeyEvent(KeyEvent(KeyEvent.ACTION_DOWN, code))
        audio.dispatchMediaKeyEvent(KeyEvent(KeyEvent.ACTION_UP, code))
    }

    private val resumeTimeout = Runnable { resumeIfPaused() }

    private fun resumeIfPaused() {
        if (!pausedForSwitch) return
        pausedForSwitch = false
        main.removeCallbacks(resumeTimeout)
        sendMediaKey(KeyEvent.KEYCODE_MEDIA_PLAY)
    }

    // endregion

    // region Decisions

    private val tick = object : Runnable {
        override fun run() {
            checkMusic()
            val inCall = audio.mode != AudioManager.MODE_NORMAL
            handle(policy.onTick(prefs.policyConfig(), audio.isMusicActive || inCall))
            refreshConnection()
            updateNotification()
            main.postDelayed(this, TICK_MS)
        }
    }

    private fun handle(decision: SwitchPolicy.Decision) {
        when (decision) {
            SwitchPolicy.Decision.None -> Unit
            is SwitchPolicy.Decision.Connect -> connectNow(decision.reason, decision.resumePlayback)
            is SwitchPolicy.Decision.Release -> releaseNow(decision.reason)
        }
    }

    private fun connectNow(reason: String, resumePlayback: Boolean) {
        val address = prefs.deviceAddress ?: run {
            EventLog.add("앱에서 AirPods를 먼저 선택하세요")
            return
        }
        EventLog.add("연결 시도 ($reason)")
        if (resumePlayback && prefs.pauseWhileSwitching && audio.isMusicActive) {
            // Keep the music from blaring out of the phone speaker while the AirPods connect.
            pausedForSwitch = true
            sendMediaKey(KeyEvent.KEYCODE_MEDIA_PAUSE)
            main.postDelayed(resumeTimeout, RESUME_TIMEOUT_MS)
        }
        worker.execute {
            val result = connectors.connect(address)
            main.post {
                PodState.lastBackend = result.backend
                if (result.ok) {
                    EventLog.add("연결 요청 완료 · ${result.backend}")
                } else {
                    EventLog.add("자동 연결 불가 · ${result.detail}")
                    showConnectPrompt(reason)
                    resumeIfPaused()
                }
            }
        }
    }

    private fun releaseNow(reason: String) {
        val address = prefs.deviceAddress ?: return
        EventLog.add("놓아주기 ($reason)")
        worker.execute {
            val result = connectors.disconnect(address)
            main.post {
                PodState.lastBackend = result.backend
                EventLog.add(
                    if (result.ok) "연결 해제 완료 · ${result.backend} — 이제 애플 기기가 가져갈 수 있어요"
                    else "연결 해제 불가 · ${result.detail}"
                )
            }
        }
    }

    // endregion

    // region BLE scanning

    private val scanCallback = object : ScanCallback() {
        override fun onScanResult(callbackType: Int, result: ScanResult) = onScan(result)

        override fun onBatchScanResults(results: MutableList<ScanResult>) = results.forEach(::onScan)

        override fun onScanFailed(errorCode: Int) {
            scanning = false
            PodState.scanning = false
            EventLog.add("BLE 스캔 실패 (코드 $errorCode)")
        }
    }

    private fun onScan(result: ScanResult) {
        val data = result.scanRecord?.getManufacturerSpecificData(ProximityParser.APPLE_COMPANY_ID) ?: return
        val status = ProximityParser.parse(data, result.rssi, System.currentTimeMillis()) ?: return
        val config = prefs.policyConfig()

        if (policy.connected && config.learnedModel == null && status.rssi >= LEARN_RSSI) {
            // While our AirPods are connected and right here, the strongest Apple audio signal is theirs.
            prefs.learnedModel = status.model
            EventLog.add("내 AirPods 모델 인식: ${status.modelName}")
        }
        if (!policy.matches(status, config)) return

        PodState.lastStatus = status
        handle(policy.onProximity(status, config))
        updateNotification()
    }

    private fun startScan() {
        val btAdapter = adapter ?: return
        if (scanning || !btAdapter.isEnabled) return
        val scanner = btAdapter.bluetoothLeScanner ?: return

        // Android blocks apps that restart scans too often, so space restarts out.
        val wait = lastScanStartAt + MIN_SCAN_RESTART_MS - SystemClock.elapsedRealtime()
        if (wait > 0) {
            main.removeCallbacks(delayedScanStart)
            main.postDelayed(delayedScanStart, wait)
            return
        }

        val filter = ScanFilter.Builder()
            .setManufacturerData(
                ProximityParser.APPLE_COMPANY_ID,
                byteArrayOf(ProximityParser.TYPE_PROXIMITY_PAIRING.toByte(), ProximityParser.PROXIMITY_PAIRING_LENGTH.toByte()),
                byteArrayOf(-1, -1),
            )
            .build()
        val settings = ScanSettings.Builder()
            .setScanMode(if (screenOn) ScanSettings.SCAN_MODE_BALANCED else ScanSettings.SCAN_MODE_LOW_POWER)
            .build()
        try {
            scanner.startScan(listOf(filter), settings, scanCallback)
            scanning = true
            PodState.scanning = true
            lastScanStartAt = SystemClock.elapsedRealtime()
        } catch (e: Exception) {
            EventLog.add("BLE 스캔 시작 실패: ${e.message}")
        }
    }

    private val delayedScanStart = Runnable { startScan() }

    private fun stopScan() {
        main.removeCallbacks(delayedScanStart)
        if (!scanning) return
        runCatching { adapter?.bluetoothLeScanner?.stopScan(scanCallback) }
        scanning = false
        PodState.scanning = false
    }

    private fun restartScan() {
        stopScan()
        startScan()
    }

    // endregion

    // region Notifications

    private fun createChannels() {
        notifications.createNotificationChannel(
            NotificationChannel(CHANNEL_STATUS, "AirPods 상태", NotificationManager.IMPORTANCE_LOW).apply {
                setShowBadge(false)
            }
        )
        notifications.createNotificationChannel(
            NotificationChannel(CHANNEL_PROMPT, "연결 안내", NotificationManager.IMPORTANCE_HIGH)
        )
    }

    private fun servicePendingIntent(action: String, requestCode: Int): PendingIntent =
        PendingIntent.getService(
            this, requestCode,
            Intent(this, PodSwitchService::class.java).setAction(action),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )

    private fun buildNotification(): Notification {
        val name = prefs.deviceName ?: "AirPods"
        val recent = policy.recentStatus()
        val state = when {
            PodState.connected -> "연결됨"
            recent != null -> "근처에 있음"
            prefs.deviceAddress == null -> "앱에서 AirPods를 선택하세요"
            else -> "찾는 중"
        }
        val openApp = PendingIntent.getActivity(
            this, 0, Intent(this, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE,
        )
        val builder = Notification.Builder(this, CHANNEL_STATUS)
            .setSmallIcon(R.drawable.ic_stat_pods)
            .setContentTitle("$name · $state")
            .setContentText(recent?.summary() ?: "AirPods 신호 기다리는 중")
            .setSubText(ShizukuBridge.statusText())
            .setContentIntent(openApp)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
        if (prefs.deviceAddress != null) {
            builder.addAction(
                if (PodState.connected) {
                    Notification.Action.Builder(null, "놓아주기", servicePendingIntent(ACTION_RELEASE, 1)).build()
                } else {
                    Notification.Action.Builder(null, "연결", servicePendingIntent(ACTION_CONNECT, 2)).build()
                }
            )
        }
        return builder.build()
    }

    private fun updateNotification(force: Boolean = false) {
        if (!started) return
        val recent = policy.recentStatus()
        val key = "${PodState.connected}|${recent?.summary()?.substringBeforeLast('·')}|${ShizukuBridge.statusText()}"
        if (!force && key == lastNotificationKey) return
        lastNotificationKey = key
        notifications.notify(NOTIFICATION_ID, buildNotification())
    }

    /** Without a working connector, at least turn "dig through settings" into one tap. */
    private fun showConnectPrompt(reason: String) {
        val openSettings = PendingIntent.getActivity(
            this, 3,
            Intent(Settings.ACTION_BLUETOOTH_SETTINGS).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            PendingIntent.FLAG_IMMUTABLE,
        )
        val notification = Notification.Builder(this, CHANNEL_PROMPT)
            .setSmallIcon(R.drawable.ic_stat_pods)
            .setContentTitle("${prefs.deviceName ?: "AirPods"} 연결하기 ($reason)")
            .setContentText("탭하면 블루투스 설정이 열려요. Shizuku를 켜 두면 자동으로 연결돼요.")
            .setContentIntent(openSettings)
            .setAutoCancel(true)
            .setTimeoutAfter(PROMPT_TIMEOUT_MS)
            .build()
        notifications.notify(PROMPT_NOTIFICATION_ID, notification)
    }

    // endregion

    companion object {
        const val ACTION_CONNECT = "io.github.lunarjg.podswitch.CONNECT"
        const val ACTION_RELEASE = "io.github.lunarjg.podswitch.RELEASE"
        const val ACTION_REFRESH = "io.github.lunarjg.podswitch.REFRESH"
        const val ACTION_STOP = "io.github.lunarjg.podswitch.STOP"

        private const val CHANNEL_STATUS = "status"
        private const val CHANNEL_PROMPT = "prompt"
        private const val NOTIFICATION_ID = 1
        private const val PROMPT_NOTIFICATION_ID = 2

        private const val TICK_MS = 20_000L
        private const val MIN_SCAN_RESTART_MS = 7_000L
        private const val RESUME_DELAY_MS = 1_200L
        private const val RESUME_TIMEOUT_MS = 12_000L
        private const val PROMPT_TIMEOUT_MS = 60_000L
        private const val LEARN_RSSI = -60

        fun hasPermissions(context: Context): Boolean =
            listOf(Manifest.permission.BLUETOOTH_SCAN, Manifest.permission.BLUETOOTH_CONNECT).all {
                context.checkSelfPermission(it) == PackageManager.PERMISSION_GRANTED
            }

        fun start(context: Context) {
            if (hasPermissions(context)) {
                context.startForegroundService(Intent(context, PodSwitchService::class.java))
            }
        }

        /** Sends [action] to the service if it is running. */
        fun send(context: Context, action: String) {
            if (PodState.serviceRunning) {
                context.startService(Intent(context, PodSwitchService::class.java).setAction(action))
            }
        }

        fun stop(context: Context) {
            context.stopService(Intent(context, PodSwitchService::class.java))
        }
    }
}
