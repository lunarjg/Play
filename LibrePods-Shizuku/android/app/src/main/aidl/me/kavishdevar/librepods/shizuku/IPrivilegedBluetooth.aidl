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


package me.kavishdevar.librepods.shizuku;

// Runs inside a Shizuku user service under the shell (or root) uid, which holds the
// BLUETOOTH_PRIVILEGED and MODIFY_PHONE_STATE permissions LibrePods otherwise needs root for.
// Results start with "OK" or "FAIL".
interface IPrivilegedBluetooth {
    // Transaction code reserved by Shizuku for stopping the user service.
    void destroy() = 16777114;

    // Allows and connects (true) or forbids and drops (false) A2DP and HFP for the device,
    // the same thing AirPodsService.connectAudio/disconnectAudio do with root.
    String setAudioEnabled(String address, boolean enabled) = 1;

    // Drops every profile of the device.
    String disconnectDevice(String address) = 2;

    String info() = 3;
}
