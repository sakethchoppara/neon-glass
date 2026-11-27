/*
    Neon Glass lock screen for Plasma's screen locker (kscreenlocker_greet).
    Based on Plasma's own LockScreen.qml (SPDX-FileCopyrightText: 2014 Aleix Pol Gonzalez, GPL-2.0-or-later).
*/
import QtQuick

Item {
    id: root
    property bool debug: false
    property string notification
    signal clearPassword()
    signal notificationRepeated()

    // properties and signals kscreenlocker looks for
    property bool viewVisible: false
    property bool suspendToRamSupported: false
    property bool suspendToDiskSupported: false
    signal suspendToDisk()
    signal suspendToRam()

    implicitWidth: 800
    implicitHeight: 600

    LockScreenUi { anchors.fill: parent; focus: true }
}
