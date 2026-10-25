package io.github.lunarjg.podswitch;

// Runs inside a Shizuku user service (shell or root uid), which holds the privileged
// Bluetooth permissions a normal app cannot get. Results start with "OK" or "FAIL".
interface IPrivilegedBt {
    // Transaction code reserved by Shizuku for stopping the user service.
    void destroy() = 16777114;

    String connect(String address) = 1;
    String disconnect(String address) = 2;
    String info() = 3;
}
