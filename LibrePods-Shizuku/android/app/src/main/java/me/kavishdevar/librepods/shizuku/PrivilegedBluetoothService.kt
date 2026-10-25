/*
    LibrePods - AirPods liberated from Apple’s ecosystem
    Copyright (C) 2025 LibrePods contributors

    This program is free software: you can redistribute it and/or modify
    it under the terms of the GNU General Public License as published by
    the Free Software Foundation, either version 3 of the License, or
    any later version.

    This program is distributed in the hope that it will be useful,
    but WITHOUT ANY WARRANTY; without even the implied warranty of
    MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
    GNU General Public License for more details.

    You should have received a copy of the GNU General Public License
    along with this program.  If not, see <https://www.gnu.org/licenses/>.
*/


package me.kavishdevar.librepods.shizuku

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
import androidx.annotation.Keep
import org.lsposed.hiddenapibypass.HiddenApiBypass
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import kotlin.system.exitProcess

/**
 * Shizuku user service. Shizuku runs this class in its own process under the shell (ADB) or root
 * uid, so the hidden connection-policy and connect/disconnect APIs are allowed here even on an
 * unrooted phone.
 */
@Keep
@SuppressLint("MissingPermission", "PrivateApi", "DiscouragedPrivateApi")
class PrivilegedBluetoothService : IPrivilegedBluetooth.Stub {

    private val providedContext: Context?

    @Keep
    constructor() : super() {
        providedContext = null
    }

    /** Shizuku API 13+ passes a Context when the class declares this constructor. */
    @Keep
    constructor(context: Context) : super() {
        providedContext = context
    }

    init {
        runCatching { HiddenApiBypass.addHiddenApiExemptions("L") }
    }

    private val shellContext: Context by lazy { ShellContext(providedContext ?: systemContext()) }

    private val adapter: BluetoothAdapter by lazy {
        // Built from a shell-identity context so Bluetooth attributes every call to the shell
        // package, whose uid matches ours.
        val ctor = BluetoothManager::class.java.getDeclaredConstructor(Context::class.java)
        ctor.isAccessible = true
        (ctor.newInstance(shellContext) as BluetoothManager).adapter ?: error("no Bluetooth adapter")
    }

    override fun destroy() {
        exitProcess(0)
    }

    override fun info(): String = result {
        "OK uid=${Process.myUid()} sdk=${Build.VERSION.SDK_INT} bt=${if (adapter.isEnabled) "on" else "off"}"
    }

    override fun setAudioEnabled(address: String, enabled: Boolean): String = result {
        val device = adapter.getRemoteDevice(address)
        val errors = mutableListOf<String>()
        val done = PROFILES.filter { profile ->
            try {
                withProxy(profile) { proxy ->
                    proxy.javaClass
                        .getMethod("setConnectionPolicy", BluetoothDevice::class.java, Int::class.javaPrimitiveType)
                        .invoke(proxy, device, if (enabled) POLICY_ALLOWED else POLICY_FORBIDDEN)
                    if (enabled) {
                        proxy.javaClass.getMethod("connect", BluetoothDevice::class.java).invoke(proxy, device)
                    }
                    true
                }
            } catch (t: Throwable) {
                errors += "profile $profile: ${t.rootMessage()}"
                false
            }
        }
        if (done.isNotEmpty()) "OK profiles=$done" else "FAIL ${errors.joinToString("; ")}"
    }

    override fun disconnectDevice(address: String): String = result {
        val device = adapter.getRemoteDevice(address)
        val status = BluetoothDevice::class.java.getMethod("disconnect").invoke(device) as Int
        if (status == STATUS_SUCCESS) "OK" else "FAIL status=$status"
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
        check(adapter.getProfileProxy(shellContext, listener, profile)) { "getProfileProxy failed" }
        check(latch.await(PROXY_TIMEOUT_S, TimeUnit.SECONDS)) { "profile proxy timed out" }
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
