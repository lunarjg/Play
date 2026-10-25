package io.github.lunarjg.podswitch.ui

import android.Manifest
import android.annotation.SuppressLint
import android.app.Activity
import android.app.AlertDialog
import android.bluetooth.BluetoothManager
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.provider.Settings
import android.widget.Button
import android.widget.Switch
import android.widget.TextView
import android.widget.Toast
import io.github.lunarjg.podswitch.R
import io.github.lunarjg.podswitch.ble.PodModels
import io.github.lunarjg.podswitch.bt.ShizukuBridge
import io.github.lunarjg.podswitch.core.EventLog
import io.github.lunarjg.podswitch.core.PodState
import io.github.lunarjg.podswitch.core.PodSwitchService
import io.github.lunarjg.podswitch.core.Prefs
import rikka.shizuku.Shizuku

@SuppressLint("MissingPermission", "SetTextI18n", "UseSwitchCompatOrMaterialCode")
class MainActivity : Activity() {

    private lateinit var prefs: Prefs
    private val main = Handler(Looper.getMainLooper())

    private lateinit var statusText: TextView
    private lateinit var logText: TextView
    private lateinit var serviceSwitch: Switch
    private lateinit var permissionButton: Button
    private lateinit var shizukuButton: Button
    private lateinit var batteryButton: Button
    private lateinit var deviceButton: Button
    private lateinit var releaseButton: Button

    private val refresher = object : Runnable {
        override fun run() {
            refresh()
            main.postDelayed(this, 1_000)
        }
    }

    private val shizukuResult = Shizuku.OnRequestPermissionResultListener { _, grantResult ->
        main.post {
            EventLog.add(if (grantResult == PackageManager.PERMISSION_GRANTED) "Shizuku 권한 허용됨" else "Shizuku 권한 거부됨")
            refresh()
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setContentView(R.layout.activity_main)
        prefs = Prefs(this)

        statusText = findViewById(R.id.status)
        logText = findViewById(R.id.log)
        serviceSwitch = findViewById(R.id.switch_service)
        permissionButton = findViewById(R.id.button_permissions)
        shizukuButton = findViewById(R.id.button_shizuku)
        batteryButton = findViewById(R.id.button_battery)
        deviceButton = findViewById(R.id.button_device)
        releaseButton = findViewById(R.id.button_release_after)

        permissionButton.setOnClickListener { requestRuntimePermissions() }
        shizukuButton.setOnClickListener { setUpShizuku() }
        batteryButton.setOnClickListener { requestBatteryExemption() }
        deviceButton.setOnClickListener { pickDevice() }
        releaseButton.setOnClickListener { pickReleaseDelay() }
        findViewById<Button>(R.id.button_connect).setOnClickListener {
            ifServiceRunning { PodSwitchService.send(this, PodSwitchService.ACTION_CONNECT) }
        }
        findViewById<Button>(R.id.button_disconnect).setOnClickListener {
            ifServiceRunning { PodSwitchService.send(this, PodSwitchService.ACTION_RELEASE) }
        }
        findViewById<Button>(R.id.button_reset_model).setOnClickListener {
            prefs.learnedModel = null
            EventLog.add("인식한 모델 초기화 — AirPods를 연결한 채 휴대폰 옆에 두면 다시 인식해요")
            refresh()
        }

        serviceSwitch.setOnCheckedChangeListener { _, checked -> onServiceToggled(checked) }
        bindOption(R.id.switch_lid, { prefs.connectOnLidOpen }) { prefs.connectOnLidOpen = it }
        bindOption(R.id.switch_ear, { prefs.connectOnInEar }) { prefs.connectOnInEar = it }
        bindOption(R.id.switch_playback, { prefs.takeoverOnPlayback }) { prefs.takeoverOnPlayback = it }
        bindOption(R.id.switch_call, { prefs.takeoverOnCall }) { prefs.takeoverOnCall = it }
        bindOption(R.id.switch_busy, { prefs.takeoverWhenBusy }) { prefs.takeoverWhenBusy = it }
        bindOption(R.id.switch_pause, { prefs.pauseWhileSwitching }) { prefs.pauseWhileSwitching = it }

        Shizuku.addRequestPermissionResultListener(shizukuResult)
    }

    override fun onResume() {
        super.onResume()
        if (prefs.serviceEnabled && !PodState.serviceRunning) PodSwitchService.start(this)
        main.post(refresher)
    }

    override fun onPause() {
        super.onPause()
        main.removeCallbacks(refresher)
    }

    override fun onDestroy() {
        Shizuku.removeRequestPermissionResultListener(shizukuResult)
        super.onDestroy()
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (prefs.serviceEnabled) PodSwitchService.start(this)
        refresh()
    }

    private fun bindOption(id: Int, get: () -> Boolean, set: (Boolean) -> Unit) {
        val view = findViewById<Switch>(id)
        view.isChecked = get()
        view.setOnCheckedChangeListener { _, checked -> set(checked) }
    }

    private fun onServiceToggled(checked: Boolean) {
        if (checked == (prefs.serviceEnabled && PodState.serviceRunning)) return
        if (checked) {
            if (!PodSwitchService.hasPermissions(this)) {
                serviceSwitch.isChecked = false
                requestRuntimePermissions()
                return
            }
            if (prefs.deviceAddress == null) {
                serviceSwitch.isChecked = false
                Toast.makeText(this, "먼저 AirPods를 선택하세요", Toast.LENGTH_SHORT).show()
                pickDevice()
                return
            }
            prefs.serviceEnabled = true
            PodSwitchService.start(this)
        } else {
            prefs.serviceEnabled = false
            PodSwitchService.stop(this)
        }
    }

    private fun ifServiceRunning(block: () -> Unit) {
        if (PodState.serviceRunning) block() else Toast.makeText(this, "먼저 서비스를 켜세요", Toast.LENGTH_SHORT).show()
    }

    private fun requestRuntimePermissions() {
        val wanted = mutableListOf(Manifest.permission.BLUETOOTH_SCAN, Manifest.permission.BLUETOOTH_CONNECT)
        if (Build.VERSION.SDK_INT >= 33) wanted += Manifest.permission.POST_NOTIFICATIONS
        requestPermissions(wanted.toTypedArray(), 1)
    }

    private fun setUpShizuku() {
        when {
            ShizukuBridge.hasPermission() -> Toast.makeText(this, "Shizuku 준비 완료", Toast.LENGTH_SHORT).show()
            ShizukuBridge.isRunning() -> ShizukuBridge.requestPermission()
            else -> {
                val launch = packageManager.getLaunchIntentForPackage(SHIZUKU_PACKAGE)
                AlertDialog.Builder(this)
                    .setTitle("Shizuku가 필요해요")
                    .setMessage(
                        "일반 앱은 안드로이드 정책상 블루투스 기기를 직접 연결·해제할 수 없어요. " +
                            "Shizuku를 켜면 이 앱이 ADB 권한으로 AirPods를 자동 연결하고 놓아줄 수 있어요.\n\n" +
                            "1. Shizuku 설치\n2. 개발자 옵션 → 무선 디버깅 켜기\n" +
                            "3. Shizuku 앱에서 '무선 디버깅으로 시작'\n4. 이 화면으로 돌아와 다시 누르기\n\n" +
                            "휴대폰을 재부팅하면 Shizuku를 다시 시작해야 해요."
                    )
                    .setPositiveButton(if (launch != null) "Shizuku 열기" else "Shizuku 설치") { _, _ ->
                        startActivity(
                            launch ?: Intent(Intent.ACTION_VIEW, Uri.parse("market://details?id=$SHIZUKU_PACKAGE"))
                        )
                    }
                    .setNegativeButton("닫기", null)
                    .show()
            }
        }
    }

    @SuppressLint("BatteryLife")
    private fun requestBatteryExemption() {
        val power = getSystemService(PowerManager::class.java)
        if (power.isIgnoringBatteryOptimizations(packageName)) {
            Toast.makeText(this, "이미 배터리 최적화에서 제외됐어요", Toast.LENGTH_SHORT).show()
            return
        }
        startActivity(Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS, Uri.parse("package:$packageName")))
    }

    private fun pickDevice() {
        if (!PodSwitchService.hasPermissions(this)) {
            requestRuntimePermissions()
            return
        }
        val adapter = getSystemService(BluetoothManager::class.java)?.adapter
        val bonded = adapter?.bondedDevices.orEmpty()
            .sortedWith(compareByDescending<android.bluetooth.BluetoothDevice> { it.name?.contains("AirPods", true) == true }.thenBy { it.name })
        if (bonded.isEmpty()) {
            Toast.makeText(this, "등록된 블루투스 기기가 없어요. 먼저 AirPods를 한 번 페어링하세요.", Toast.LENGTH_LONG).show()
            return
        }
        val labels = bonded.map { "${it.name ?: "이름 없음"}\n${it.address}" }.toTypedArray()
        AlertDialog.Builder(this)
            .setTitle("내 AirPods 선택")
            .setItems(labels) { _, which ->
                val device = bonded[which]
                if (device.address != prefs.deviceAddress) prefs.learnedModel = null
                prefs.deviceAddress = device.address
                prefs.deviceName = device.name
                EventLog.add("기기 선택: ${device.name}")
                PodSwitchService.send(this, PodSwitchService.ACTION_REFRESH)
                refresh()
            }
            .show()
    }

    private fun pickReleaseDelay() {
        val labels = RELEASE_OPTIONS.map { if (it == 0) "끄기 (계속 연결 유지)" else "${it}분" }.toTypedArray()
        AlertDialog.Builder(this)
            .setTitle("휴대폰에서 소리가 없으면 놓아주기")
            .setSingleChoiceItems(labels, RELEASE_OPTIONS.indexOf(prefs.releaseAfterMinutes)) { dialog, which ->
                prefs.releaseAfterMinutes = RELEASE_OPTIONS[which]
                dialog.dismiss()
                refresh()
            }
            .show()
    }

    private fun refresh() {
        val btReady = PodSwitchService.hasPermissions(this)
        val battery = getSystemService(PowerManager::class.java).isIgnoringBatteryOptimizations(packageName)
        permissionButton.text = if (btReady) "✓ 블루투스 권한 허용됨" else "블루투스·알림 권한 허용"
        shizukuButton.text = (if (ShizukuBridge.hasPermission()) "✓ " else "") + ShizukuBridge.statusText()
        batteryButton.text = if (battery) "✓ 배터리 최적화 제외됨" else "배터리 최적화에서 제외"
        deviceButton.text = prefs.deviceName?.let { "AirPods: $it (변경)" } ?: "내 AirPods 선택"
        releaseButton.text = "소리 없을 때 놓아주기: " +
            if (prefs.releaseAfterMinutes == 0) "끄기" else "${prefs.releaseAfterMinutes}분 후"

        val running = PodState.serviceRunning
        if (serviceSwitch.isChecked != (prefs.serviceEnabled && running)) {
            serviceSwitch.isChecked = prefs.serviceEnabled && running
        }

        val status = PodState.lastStatus
        val seen = status?.let { "${(System.currentTimeMillis() - it.seenAt) / 1000}초 전 · ${it.summary()}" } ?: "아직 없음"
        statusText.text = buildString {
            appendLine("서비스: " + if (running) "실행 중" + (if (PodState.scanning) " · BLE 스캔 중" else "") else "꺼짐")
            appendLine("AirPods: " + (prefs.deviceName ?: "선택 안 됨") + " · " + if (PodState.connected) "연결됨" else "연결 안 됨")
            appendLine("자동 연결 방식: " + ShizukuBridge.statusText() + (PodState.lastBackend?.let { " · 마지막: $it" } ?: ""))
            appendLine("인식한 모델: " + (prefs.learnedModel?.let { PodModels.name(it) } ?: "아직 없음 (연결된 AirPods를 휴대폰 옆에 두세요)"))
            append("최근 신호: $seen")
        }
        logText.text = EventLog.text().ifEmpty { "기록 없음" }
    }

    private companion object {
        const val SHIZUKU_PACKAGE = "moe.shizuku.privileged.api"
        val RELEASE_OPTIONS = listOf(0, 1, 3, 5, 10, 30)
    }
}
