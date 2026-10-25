package io.github.lunarjg.podswitch.bt

import android.content.ComponentName
import android.content.ServiceConnection
import android.content.pm.PackageManager
import android.os.IBinder
import android.os.SystemClock
import io.github.lunarjg.podswitch.BuildConfig
import io.github.lunarjg.podswitch.IPrivilegedBt
import rikka.shizuku.Shizuku

/** Binds [PrivilegedBtService] through Shizuku and hands out its interface. */
object ShizukuBridge {
    const val PERMISSION_REQUEST_CODE = 4201

    @Volatile
    private var service: IPrivilegedBt? = null

    @Volatile
    private var binding = false

    private val args by lazy {
        Shizuku.UserServiceArgs(ComponentName(BuildConfig.APPLICATION_ID, PrivilegedBtService::class.java.name))
            .daemon(false)
            .processNameSuffix("privbt")
            .debuggable(BuildConfig.DEBUG)
            .version(BuildConfig.VERSION_CODE)
    }

    private val connection = object : ServiceConnection {
        override fun onServiceConnected(name: ComponentName?, binder: IBinder?) {
            binding = false
            service = if (binder != null && binder.pingBinder()) IPrivilegedBt.Stub.asInterface(binder) else null
        }

        override fun onServiceDisconnected(name: ComponentName?) {
            binding = false
            service = null
        }
    }

    fun isRunning(): Boolean = try {
        Shizuku.pingBinder()
    } catch (_: Throwable) {
        false
    }

    fun hasPermission(): Boolean = isRunning() && try {
        !Shizuku.isPreV11() && Shizuku.checkSelfPermission() == PackageManager.PERMISSION_GRANTED
    } catch (_: Throwable) {
        false
    }

    fun requestPermission() {
        if (isRunning() && !hasPermission()) Shizuku.requestPermission(PERMISSION_REQUEST_CODE)
    }

    fun statusText(): String = when {
        !isRunning() -> "Shizuku 꺼짐"
        !hasPermission() -> "Shizuku 실행 중 · 권한 필요"
        service != null -> "Shizuku 연결됨"
        else -> "Shizuku 권한 허용됨"
    }

    /** Blocks (off the main thread) until the user service is bound, or returns null. */
    fun awaitService(timeoutMs: Long = 5_000): IPrivilegedBt? {
        service?.let { if (it.asBinder().pingBinder()) return it }
        service = null
        if (!hasPermission()) return null
        if (!binding) {
            binding = true
            try {
                Shizuku.bindUserService(args, connection)
            } catch (t: Throwable) {
                binding = false
                return null
            }
        }
        val deadline = SystemClock.elapsedRealtime() + timeoutMs
        while (SystemClock.elapsedRealtime() < deadline) {
            service?.let { return it }
            SystemClock.sleep(100)
        }
        binding = false
        return null
    }
}
