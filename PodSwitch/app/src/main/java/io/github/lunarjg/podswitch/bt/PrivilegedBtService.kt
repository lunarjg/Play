package io.github.lunarjg.podswitch.bt

import android.annotation.SuppressLint
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothProfile
import android.content.AttributionSource
import android.content.Context
import android.content.ContextWrapper
import android.os.Build
import android.os.Looper
import android.os.Process
import io.github.lunarjg.podswitch.IPrivilegedBt
import org.lsposed.hiddenapibypass.HiddenApiBypass
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import kotlin.system.exitProcess

/**
 * Shizuku user service. Shizuku starts this class in its own process under the shell (ADB) or root
 * uid, which holds BLUETOOTH_PRIVILEGED and MODIFY_PHONE_STATE. That is what lets us call the
 * hidden connect/disconnect APIs that Android reserves for system apps.
 */
@SuppressLint("MissingPermission", "PrivateApi", "DiscouragedPrivateApi")
class PrivilegedBtService : IPrivilegedBt.Stub {

    private val providedContext: Context?

    constructor() : super() {
        providedContext = null
    }

    /** Shizuku API 13+ passes a Context when the class declares this constructor. */
    constructor(context: Context) : super() {
        providedContext = context
    }

    init {
        runCatching { HiddenApiBypass.addHiddenApiExemptions("L") }
    }

    private val shellContext: Context by lazy { ShellContext(providedContext ?: systemContext()) }

    private val adapter: BluetoothAdapter by lazy {
        // Built from our shell-identity context so every Bluetooth call is attributed to the shell
        // package, whose uid matches the caller.
        val ctor = BluetoothManager::class.java.getDeclaredConstructor(Context::class.java)
        ctor.isAccessible = true
        (ctor.newInstance(shellContext) as BluetoothManager).adapter ?: error("Bluetooth 어댑터 없음")
    }

    override fun destroy() {
        exitProcess(0)
    }

    override fun info(): String = result {
        "OK uid=${Process.myUid()} sdk=${Build.VERSION.SDK_INT} bt=${if (adapter.isEnabled) "on" else "off"}"
    }

    override fun connect(address: String): String = result {
        val device = adapter.getRemoteDevice(address)
        val errors = mutableListOf<String>()

        if (Build.VERSION.SDK_INT >= 33) {
            // Connects every enabled profile (A2DP + HFP) in one call.
            try {
                val status = BluetoothDevice::class.java.getMethod("connect").invoke(device) as Int
                if (status == STATUS_SUCCESS) return@result "OK device.connect()"
                errors += "device.connect()=$status"
            } catch (t: Throwable) {
                errors += "device.connect(): ${t.rootMessage()}"
            }
        }

        val connected = PROFILES.filter { profile ->
            try {
                withProxy(profile) { proxy ->
                    allowProfile(proxy, device)
                    proxy.javaClass.getMethod("connect", BluetoothDevice::class.java).invoke(proxy, device) as Boolean
                }
            } catch (t: Throwable) {
                errors += "profile $profile: ${t.rootMessage()}"
                false
            }
        }
        if (connected.isNotEmpty()) "OK profiles=$connected" else "FAIL ${errors.joinToString("; ")}"
    }

    override fun disconnect(address: String): String = result {
        val device = adapter.getRemoteDevice(address)
        val errors = mutableListOf<String>()

        if (Build.VERSION.SDK_INT >= 33) {
            try {
                val status = BluetoothDevice::class.java.getMethod("disconnect").invoke(device) as Int
                if (status == STATUS_SUCCESS) return@result "OK device.disconnect()"
                errors += "device.disconnect()=$status"
            } catch (t: Throwable) {
                errors += "device.disconnect(): ${t.rootMessage()}"
            }
        }

        val disconnected = PROFILES.filter { profile ->
            try {
                withProxy(profile) { proxy ->
                    proxy.javaClass.getMethod("disconnect", BluetoothDevice::class.java).invoke(proxy, device) as Boolean
                }
            } catch (t: Throwable) {
                errors += "profile $profile: ${t.rootMessage()}"
                false
            }
        }
        if (disconnected.isNotEmpty()) "OK profiles=$disconnected" else "FAIL ${errors.joinToString("; ")}"
    }

    /** A profile the user switched off in Bluetooth settings would otherwise refuse to connect. */
    private fun allowProfile(proxy: BluetoothProfile, device: BluetoothDevice) {
        runCatching {
            val policy = proxy.javaClass.getMethod("getConnectionPolicy", BluetoothDevice::class.java)
                .invoke(proxy, device) as Int
            if (policy == POLICY_FORBIDDEN) {
                proxy.javaClass
                    .getMethod("setConnectionPolicy", BluetoothDevice::class.java, Int::class.javaPrimitiveType)
                    .invoke(proxy, device, POLICY_ALLOWED)
            }
        }
    }

    private fun <T> withProxy(profile: Int, block: (BluetoothProfile) -> T): T {
        val latch = CountDownLatch(1)
        var proxy: BluetoothProfile? = null
        val listener = object : BluetoothProfile.ServiceListener {
            override fun onServiceConnected(p: Int, service: BluetoothProfile) {
                proxy = service
                latch.countDown()
            }

            override fun onServiceDisconnected(p: Int) {}
        }
        check(adapter.getProfileProxy(shellContext, listener, profile)) { "getProfileProxy 실패" }
        check(latch.await(PROXY_TIMEOUT_S, TimeUnit.SECONDS)) { "프로필 연결 시간 초과" }
        val bound = proxy!!
        try {
            return block(bound)
        } finally {
            adapter.closeProfileProxy(profile, bound)
        }
    }

    private fun systemContext(): Context {
        val cls = Class.forName("android.app.ActivityThread")
        val thread = cls.getMethod("currentActivityThread").invoke(null) ?: run {
            // ActivityThread creates a Handler, which needs a Looper on this (binder) thread.
            if (Looper.myLooper() == null) Looper.prepare()
            cls.getDeclaredConstructor().apply { isAccessible = true }.newInstance().also {
                cls.getDeclaredField("sCurrentActivityThread").apply { isAccessible = true }.set(null, it)
            }
        }
        return cls.getMethod("getSystemContext").invoke(thread) as Context
    }

    private inline fun result(block: () -> String): String = try {
        block()
    } catch (t: Throwable) {
        "FAIL ${t.rootMessage()}"
    }

    private fun Throwable.rootMessage(): String {
        val root = generateSequence(this) { it.cause }.last()
        return "${root.javaClass.simpleName}: ${root.message}"
    }

    /** Presents the process as the shell package so attribution checks match our uid. */
    private class ShellContext(base: Context) : ContextWrapper(base) {
        private val source = AttributionSource.Builder(Process.myUid()).setPackageName(SHELL_PACKAGE).build()

        override fun getPackageName(): String = SHELL_PACKAGE
        override fun getOpPackageName(): String = SHELL_PACKAGE
        override fun getAttributionSource(): AttributionSource = source
        override fun getApplicationContext(): Context = this
    }

    private companion object {
        const val SHELL_PACKAGE = "com.android.shell"
        const val STATUS_SUCCESS = 0
        const val POLICY_FORBIDDEN = 0
        const val POLICY_ALLOWED = 100
        const val PROXY_TIMEOUT_S = 3L
        val PROFILES = listOf(BluetoothProfile.A2DP, BluetoothProfile.HEADSET)
    }
}
