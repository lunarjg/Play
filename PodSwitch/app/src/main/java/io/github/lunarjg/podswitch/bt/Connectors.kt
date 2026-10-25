package io.github.lunarjg.podswitch.bt

import android.annotation.SuppressLint
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothProfile
import java.lang.reflect.InvocationTargetException

data class ConnectResult(val ok: Boolean, val backend: String, val detail: String)

/** One way of making Android connect or disconnect the AirPods' audio profiles. */
interface BtConnector {
    val name: String
    fun connect(address: String): ConnectResult
    fun disconnect(address: String): ConnectResult
}

/** Uses the privileged Shizuku user service; works on stock, unrooted phones once Shizuku runs. */
class ShizukuConnector : BtConnector {
    override val name = "Shizuku"

    override fun connect(address: String) = call { it.connect(address) }

    override fun disconnect(address: String) = call { it.disconnect(address) }

    private fun call(block: (io.github.lunarjg.podswitch.IPrivilegedBt) -> String): ConnectResult {
        val service = ShizukuBridge.awaitService()
            ?: return ConnectResult(false, name, ShizukuBridge.statusText())
        return try {
            val reply = block(service)
            ConnectResult(reply.startsWith("OK"), name, reply)
        } catch (t: Throwable) {
            ConnectResult(false, name, "${t.javaClass.simpleName}: ${t.message}")
        }
    }
}

/**
 * Calls the hidden APIs from the app itself. Android only allows this for privileged apps
 * (e.g. installed as a system app on a rooted phone), so on a stock phone it reports a
 * SecurityException and we move on.
 */
@SuppressLint("MissingPermission")
class DirectConnector(
    private val device: (String) -> BluetoothDevice?,
    private val proxies: () -> List<BluetoothProfile>,
) : BtConnector {
    override val name = "직접 호출"

    override fun connect(address: String) = run(address, "connect")

    override fun disconnect(address: String) = run(address, "disconnect")

    private fun run(address: String, method: String): ConnectResult {
        val target = device(address) ?: return ConnectResult(false, name, "기기 없음")
        val errors = mutableListOf<String>()
        try {
            val status = BluetoothDevice::class.java.getMethod(method).invoke(target) as Int
            if (status == 0) return ConnectResult(true, name, "device.$method()")
            errors += "device.$method()=$status"
        } catch (t: Throwable) {
            errors += "device.$method(): ${t.describe()}"
        }
        var anyOk = false
        for (proxy in proxies()) {
            try {
                val ok = proxy.javaClass.getMethod(method, BluetoothDevice::class.java).invoke(proxy, target) as Boolean
                anyOk = anyOk || ok
            } catch (t: Throwable) {
                errors += "${proxy.javaClass.simpleName}.$method: ${t.describe()}"
            }
        }
        return if (anyOk) ConnectResult(true, name, "profile.$method()") else ConnectResult(false, name, errors.joinToString("; "))
    }

    private fun Throwable.describe(): String {
        val root = if (this is InvocationTargetException) cause ?: this else this
        return root.javaClass.simpleName + (root.message?.let { ": " + it.take(80) } ?: "")
    }
}

/** Tries each connector in order and returns the first success, or every failure. */
class ConnectorChain(private val connectors: List<BtConnector>) {
    fun connect(address: String): ConnectResult = attempt { it.connect(address) }

    fun disconnect(address: String): ConnectResult = attempt { it.disconnect(address) }

    private fun attempt(block: (BtConnector) -> ConnectResult): ConnectResult {
        val failures = mutableListOf<String>()
        for (connector in connectors) {
            val result = block(connector)
            if (result.ok) return result
            failures += "${connector.name}: ${result.detail}"
        }
        return ConnectResult(false, "없음", failures.joinToString(" / "))
    }
}
