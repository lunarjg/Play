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

import android.content.ComponentName
import android.content.ServiceConnection
import android.content.pm.PackageManager
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.SystemClock
import android.util.Log
import me.kavishdevar.librepods.BuildConfig
import rikka.shizuku.Shizuku
import java.util.concurrent.Executors

/**
 * Lets LibrePods connect and drop AirPods audio without root by running the privileged calls in
 * a Shizuku user service ([PrivilegedBluetoothService]).
 */
object ShizukuBluetooth {
    private const val TAG = "ShizukuBluetooth"
    const val SHIZUKU_PACKAGE = "moe.shizuku.privileged.api"
    private const val PERMISSION_REQUEST_CODE = 4202
    private const val BIND_TIMEOUT_MS = 5_000L

    @Volatile
    private var service: IPrivilegedBluetooth? = null

    @Volatile
    private var binding = false

    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())

    private val args by lazy {
        Shizuku.UserServiceArgs(ComponentName(BuildConfig.APPLICATION_ID, PrivilegedBluetoothService::class.java.name))
            .daemon(false)
            .processNameSuffix("privbt")
            .debuggable(BuildConfig.DEBUG)
            .version(BuildConfig.VERSION_CODE)
    }

    private val connection = object : ServiceConnection {
        override fun onServiceConnected(name: ComponentName?, binder: IBinder?) {
            binding = false
            service = if (binder != null && binder.pingBinder()) IPrivilegedBluetooth.Stub.asInterface(binder) else null
        }

        override fun onServiceDisconnected(name: ComponentName?) {
            binding = false
            service = null
        }
    }

    enum class Status { NOT_RUNNING, NO_PERMISSION, READY }

    fun isRunning(): Boolean = try {
        Shizuku.pingBinder()
    } catch (_: Throwable) {
        false
    }

    /** True when Shizuku is running and LibrePods may use it. */
    fun isAvailable(): Boolean = isRunning() && try {
        !Shizuku.isPreV11() && Shizuku.checkSelfPermission() == PackageManager.PERMISSION_GRANTED
    } catch (_: Throwable) {
        false
    }

    fun status(): Status = when {
        !isRunning() -> Status.NOT_RUNNING
        !isAvailable() -> Status.NO_PERMISSION
        else -> Status.READY
    }

    fun requestPermission() {
        if (isRunning() && !isAvailable()) Shizuku.requestPermission(PERMISSION_REQUEST_CODE)
    }

    /** Async; [onDone] runs on the main thread with whether the call succeeded. */
    fun setAudioEnabled(address: String, enabled: Boolean, onDone: ((Boolean) -> Unit)? = null) =
        call("setAudioEnabled($enabled)", onDone) { it.setAudioEnabled(address, enabled) }

    fun disconnectDevice(address: String, onDone: ((Boolean) -> Unit)? = null) =
        call("disconnectDevice", onDone) { it.disconnectDevice(address) }

    private fun call(name: String, onDone: ((Boolean) -> Unit)?, block: (IPrivilegedBluetooth) -> String) {
        worker.execute {
            val reply = try {
                awaitService()?.let(block) ?: "FAIL Shizuku user service unavailable"
            } catch (t: Throwable) {
                "FAIL ${t.javaClass.simpleName}: ${t.message}"
            }
            Log.d(TAG, "$name -> $reply")
            val ok = reply.startsWith("OK")
            onDone?.let { main.post { it(ok) } }
        }
    }

    private fun awaitService(): IPrivilegedBluetooth? {
        service?.let { if (it.asBinder().pingBinder()) return it }
        service = null
        if (!isAvailable()) return null
        if (!binding) {
            binding = true
            try {
                Shizuku.bindUserService(args, connection)
            } catch (t: Throwable) {
                binding = false
                Log.w(TAG, "bindUserService failed: $t")
                return null
            }
        }
        val deadline = SystemClock.elapsedRealtime() + BIND_TIMEOUT_MS
        while (SystemClock.elapsedRealtime() < deadline) {
            service?.let { return it }
            SystemClock.sleep(100)
        }
        binding = false
        return null
    }
}
