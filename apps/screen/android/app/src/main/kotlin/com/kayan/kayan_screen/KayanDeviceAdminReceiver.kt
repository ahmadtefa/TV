package com.kayan.kayan_screen

import android.app.admin.DeviceAdminReceiver

/**
 * Makes the screen provisionable as device owner, which is what turns the
 * kiosk into a real kiosk: the panel cannot leave the app, and only the
 * manager token on the network can open it.
 *
 * It holds no policies and does nothing by itself; it exists so the device can
 * be provisioned with `adb shell dpm set-device-owner` before the screen is
 * installed at the reception desk.
 */
class KayanDeviceAdminReceiver : DeviceAdminReceiver()
