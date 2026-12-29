import QtQuick 2.15
import QtQuick.Controls 2.15
import QtQuick.Layouts 1.15
import QtQuick.Window 2.15

import ComputerModel 1.0
import AppModel 1.0
import ComputerManager 1.0
import StreamingPreferences 1.0
import SystemProperties 1.0
import SdlGamepadKeyNavigation 1.0
import EclipseNetTest 1.0
import EclipseUpdater 1.0

Item {
    id: root
    objectName: "EclipseShell"

    // Navigation: home | library | quality | net | hud
    property string activeTab: "home"
    property int selectedPcIndex: 0
    property bool showHiddenApps: false
    property string currentPin: ""
    property bool pairingOpen: false
    property string activePreset: detectPreset()

    // Obsidian + Cyan + Amber palette (matches Eclipse PS5 / Android + Solaris)
    readonly property color colBg: "#070A12"
    readonly property color colPanel: "#0D1524"
    readonly property color colPanelAlt: "#0A101D"
    readonly property color colSoft: "#111A2E"
    readonly property color colBorder: "#32466B"
    readonly property color colCyan: "#22D3EE"
    readonly property color colCyanText: "#67E8F9"
    readonly property color colAmber: "#F59E0B"
    readonly property color colAmberText: "#FCD34D"
    readonly property color colGreen: "#4ADE80"
    readonly property color colRed: "#F87171"
    readonly property color colWhite: "#F8FAFC"
    readonly property color colMuted: "#94A3B8"
    readonly property color colDim: "#64748B"

    property int pcCount: 0
    property string initializedAppsKey: ""
    readonly property bool hasPc: pcCount > 0
    property string pcName: ""
    property bool pcOnline: false
    property bool pcPaired: false
    property bool pcBusy: false
    property bool pcWakeable: false
    property string pcAddress: ""
    property int appCountVisible: 0
    property int appCountHidden: 0

    ComputerModel {
        id: pcModel
    }

    AppModel {
        id: appModelVisible
    }

    AppModel {
        id: appModelHidden
    }

    Component.onCompleted: {
        pcModel.initialize(ComputerManager)
        pcModel.rowsInserted.connect(refreshPcSummary)
        pcModel.rowsRemoved.connect(refreshPcSummary)
        pcModel.modelReset.connect(refreshPcSummary)
        pcModel.layoutChanged.connect(refreshPcSummary)
        pcModel.dataChanged.connect(refreshPcSummary)
        pcModel.pairingCompleted.connect(function(err) {
            pairingOpen = false
            currentPin = ""
            if (err !== undefined && err !== null && err !== "") {
                shellNotice.show(err, true)
            } else {
                refreshPcSummary()
                refreshApps(true)
                shellNotice.show("PC pareado com sucesso!", false)
            }
        })
        appModelVisible.rowsInserted.connect(updateAppCounts)
        appModelVisible.rowsRemoved.connect(updateAppCounts)
        appModelVisible.modelReset.connect(updateAppCounts)
        appModelHidden.rowsInserted.connect(updateAppCounts)
        appModelHidden.rowsRemoved.connect(updateAppCounts)
        appModelHidden.modelReset.connect(updateAppCounts)

        refreshPcSummary()
        updateStartupTimer.start()
        if (StreamingPreferences.connectionWarnings === undefined) {
            // noop
        }
    }

    StackView.onActivated: {
        ComputerManager.computerAddCompleted.connect(onComputerAddCompleted)
        refreshPcSummary()
    }

    StackView.onDeactivating: {
        ComputerManager.computerAddCompleted.disconnect(onComputerAddCompleted)
    }

    function onComputerAddCompleted(success, detectedPortBlocking) {
        if (!success) {
            shellNotice.show("Não foi possível conectar a esse endereço IP. Confira se o Solaris está aberto.", true)
        } else {
            refreshPcSummary()
            shellNotice.show("PC adicionado!", false)
        }
    }

    function roleValue(model, row, roleName) {
        if (row < 0 || row >= model.rowCount()) return undefined
        var idx = model.index(row, 0)
        var roles = [
            "name", "online", "paired", "busy", "wakeable",
            "statusUnknown", "serverSupported", "details", "sleepSupported"
        ]
        var rIdx = roles.indexOf(roleName)
        return rIdx >= 0 ? model.data(idx, Qt.UserRole + rIdx) : undefined
    }

    function appRoleValue(model, row, roleIdx) {
        if (row < 0 || row >= model.rowCount()) return undefined
        return model.data(model.index(row, 0), Qt.UserRole + roleIdx)
    }

    function refreshPcSummary() {
        var count = pcModel.rowCount()
        pcCount = count
        if (count === 0) {
            selectedPcIndex = 0
            pcName = ""
            pcOnline = false
            pcPaired = false
            pcBusy = false
            pcWakeable = false
            pcAddress = ""
            initializedAppsKey = ""
            appCountVisible = 0
            appCountHidden = 0
            return
        }
        if (selectedPcIndex >= count) selectedPcIndex = 0
        pcName = roleValue(pcModel, selectedPcIndex, "name") || "PC Host"
        pcOnline = Boolean(roleValue(pcModel, selectedPcIndex, "online"))
        pcPaired = Boolean(roleValue(pcModel, selectedPcIndex, "paired"))
        pcBusy = Boolean(roleValue(pcModel, selectedPcIndex, "busy"))
        pcWakeable = Boolean(roleValue(pcModel, selectedPcIndex, "wakeable"))
        var addr = pcModel.addressAt(selectedPcIndex) || ""
        if (addr !== pcAddress) {
            pcAddress = addr
            if (netHostInput.text.trim() === "" && addr !== "") {
                netHostInput.text = addr
            }
        }
        refreshApps(false)
    }

    function refreshApps(force) {
        if (pcCount > 0 && pcOnline && pcPaired) {
            var key = selectedPcIndex + "|" + pcAddress + "|" + pcName
            if (force || initializedAppsKey !== key) {
                initializedAppsKey = key
                appModelVisible.initialize(ComputerManager, selectedPcIndex, false)
                appModelHidden.initialize(ComputerManager, selectedPcIndex, true)
            }
        } else {
            initializedAppsKey = ""
        }
        updateAppCounts()
    }

    function updateAppCounts() {
        var total = appModelHidden.rowCount()
        var vis = appModelVisible.rowCount()
        appCountVisible = vis
        appCountHidden = Math.max(0, total - vis)
    }

    function findAppIndexByName(keyword) {
        var lower = keyword.toLowerCase()
        for (var i = 0; i < appModelVisible.rowCount(); ++i) {
            var n = (appRoleValue(appModelVisible, i, 0) || "").toLowerCase()
            if (n.indexOf(lower) !== -1) return i
        }
        for (var j = 0; j < appModelHidden.rowCount(); ++j) {
            var n2 = (appRoleValue(appModelHidden, j, 0) || "").toLowerCase()
            if (n2.indexOf(lower) !== -1) return -1000 - j
        }
        return -1
    }

    function launchAppAt(model, idx) {
        if (!pcOnline || !pcPaired) return
        var session = model.createSessionForApp(idx)
        if (!session) return
        var name = appRoleValue(model, idx, 0) || "Stream"
        var component = Qt.createComponent("qrc:/gui/StreamSegue.qml")
        var segue = component.createObject(stackView, {
            "appName": name,
            "session": session,
            "isResume": false
        })
        stackView.push(segue)
    }

    function launchByKeyword(keyword) {
        var idx = findAppIndexByName(keyword)
        if (idx >= 0) {
            launchAppAt(appModelVisible, idx)
        } else if (idx <= -1000) {
            launchAppAt(appModelHidden, -(idx + 1000))
        } else if (appModelVisible.rowCount() > 0) {
            launchAppAt(appModelVisible, 0)
        } else {
            activeTab = "library"
        }
    }

    function startPairing() {
        if (!hasPc || !pcOnline) return
        currentPin = pcModel.generatePinString()
        pairingOpen = true
        pcModel.pairComputer(selectedPcIndex, currentPin)
    }

    function detectPreset() {
        if (StreamingPreferences.videoCodecConfig === StreamingPreferences.VCC_FORCE_PYROWAVE) return "pyro"
        if (StreamingPreferences.enableVrr && StreamingPreferences.ultraLowLatencyVrr) return "comp"
        if (StreamingPreferences.bitrateKbps >= 90000 && StreamingPreferences.enableHdr) return "cinema"
        return "wifi"
    }

    function applyPreset(key) {
        activePreset = key
        if (key === "pyro") {
            StreamingPreferences.videoCodecConfig = StreamingPreferences.VCC_FORCE_PYROWAVE
            StreamingPreferences.bitrateKbps = 500000
            StreamingPreferences.followDisplayResolution = true
            StreamingPreferences.followDisplayFps = true
            StreamingPreferences.enableHdr = true
            StreamingPreferences.enableVrr = true
            StreamingPreferences.ultraLowLatencyVrr = true
            StreamingPreferences.connectionWarnings = false
        } else if (key === "cinema") {
            StreamingPreferences.videoCodecConfig = StreamingPreferences.VCC_FORCE_HEVC
            StreamingPreferences.bitrateKbps = 120000
            StreamingPreferences.followDisplayResolution = true
            StreamingPreferences.followDisplayFps = true
            StreamingPreferences.enableHdr = true
            StreamingPreferences.enableVrr = false
            StreamingPreferences.ultraLowLatencyVrr = false
            StreamingPreferences.connectionWarnings = false
        } else if (key === "comp") {
            StreamingPreferences.videoCodecConfig = StreamingPreferences.VCC_FORCE_PYROWAVE
            StreamingPreferences.bitrateKbps = 350000
            StreamingPreferences.followDisplayResolution = true
            StreamingPreferences.followDisplayFps = true
            StreamingPreferences.enableVrr = true
            StreamingPreferences.ultraLowLatencyVrr = true
            StreamingPreferences.connectionWarnings = false
        } else if (key === "wifi") {
            StreamingPreferences.videoCodecConfig = StreamingPreferences.VCC_FORCE_HEVC
            StreamingPreferences.bitrateKbps = 40000
            StreamingPreferences.enableVrr = false
            StreamingPreferences.ultraLowLatencyVrr = false
            StreamingPreferences.connectionWarnings = false
        }
        StreamingPreferences.save()
        shellNotice.show("Perfil aplicado e salvo!", false)
    }

    function activeCodecLabel() {
        switch (StreamingPreferences.videoCodecConfig) {
            case StreamingPreferences.VCC_FORCE_PYROWAVE: return "PyroWave"
            case StreamingPreferences.VCC_FORCE_AV1: return "AV1"
            case StreamingPreferences.VCC_FORCE_HEVC: return "HEVC"
            case StreamingPreferences.VCC_FORCE_H264: return "H.264"
            default: return "Auto"
        }
    }

    function presetSummary() {
        var mbps = Math.round(StreamingPreferences.bitrateKbps / 1000)
        return activeCodecLabel() + " · " + mbps + " Mbps" + (StreamingPreferences.enableHdr ? " · HDR" : "")
    }

    function posterGradientColor(name, top) {
        var l = (name || "").toLowerCase()
        if (l.indexOf("playnite") !== -1) return top ? "#5B21B6" : "#11172A"
        if (l.indexOf("desktop") !== -1)  return top ? "#0E7490" : "#0F172A"
        if (l.indexOf("steam") !== -1)    return top ? "#1E40AF" : "#0F172A"
        return top ? "#1F2E4A" : "#0D1322"
    }

    // Main Obsidian gradient backdrop
    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0.0; color: "#0B111E" }
            GradientStop { position: 1.0; color: "#070A12" }
        }

        // Subtle cyan top-left & amber bottom-right ambience
        Rectangle {
            width: 520; height: 340; radius: 260
            x: -140; y: -140
            opacity: 0.14
            gradient: Gradient {
                GradientStop { position: 0.0; color: "#22D3EE" }
                GradientStop { position: 1.0; color: "transparent" }
            }
        }
        Rectangle {
            width: 460; height: 320; radius: 230
            anchors.right: parent.right; anchors.bottom: parent.bottom
            anchors.rightMargin: -140; anchors.bottomMargin: -140
            opacity: 0.11
            gradient: Gradient {
                GradientStop { position: 0.0; color: "#F59E0B" }
                GradientStop { position: 1.0; color: "transparent" }
            }
        }
    }

    // Layout: Top Header + Body (Sidebar + Content)
    ColumnLayout {
        anchors.fill: parent
        spacing: 0

        // Top Brand Bar
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 54
            color: "#CC060A12"
            Rectangle { anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom; height: 1; color: "#1E293B" }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 18
                anchors.rightMargin: 18
                spacing: 10

                Image {
                    source: "qrc:/res/moonlight.svg"
                    width: 26; height: 26
                    sourceSize: Qt.size(64, 64)
                    fillMode: Image.PreserveAspectFit
                }
                Text {
                    text: "ECLIPSE"
                    color: colWhite
                    font.pixelSize: 15
                    font.bold: true
                    font.letterSpacing: 1.4
                }
                Rectangle {
                    radius: 10
                    color: "#1F22D3EE"
                    border.color: "#5522D3EE"
                    border.width: 1
                    implicitWidth: tagLbl.implicitWidth + 16
                    implicitHeight: 22
                    Text { id: tagLbl; anchors.centerIn: parent; text: "Windows · Portátil v1.1"; color: colCyanText; font.pixelSize: 10; font.bold: true }
                }

                Item { Layout.fillWidth: true }

                // Host Status Chip
                Rectangle {
                    radius: 12
                    color: pcOnline ? "#1F10B981" : "#1FF59E0B"
                    border.color: pcOnline ? "#5534D399" : "#55F59E0B"
                    border.width: 1
                    implicitWidth: stRow.implicitWidth + 18
                    implicitHeight: 26
                    Row {
                        id: stRow
                        anchors.centerIn: parent
                        spacing: 7
                        Rectangle {
                            anchors.verticalCenter: parent.verticalCenter
                            width: 7; height: 7; radius: 4
                            color: pcOnline ? colGreen : colAmber
                        }
                        Text {
                            text: hasPc
                                ? (pcName + (pcOnline ? (EclipseNetTest.pingMs > 0 ? " · " + Math.round(EclipseNetTest.pingMs) + " ms" : " · Online") : " · Offline"))
                                : "Nenhum PC"
                            color: pcOnline ? "#6EE7B7" : colAmberText
                            font.pixelSize: 11
                            font.bold: true
                        }
                    }
                }

                // Gamepad Chip
                Rectangle {
                    visible: SdlGamepadKeyNavigation.getConnectedGamepads() > 0
                    radius: 12
                    color: "#1FF59E0B"
                    border.color: "#55F59E0B"
                    border.width: 1
                    implicitWidth: gpLbl.implicitWidth + 16
                    implicitHeight: 26
                    Text { id: gpLbl; anchors.centerIn: parent; text: "Controle ativo"; color: colAmberText; font.pixelSize: 11; font.bold: true }
                }

                // Add PC Button
                Rectangle {
                    radius: 9
                    color: addPcMouse.containsMouse ? "#28FFFFFF" : "#14FFFFFF"
                    border.color: "#3894A3B8"
                    border.width: 1
                    implicitWidth: addPcLbl.implicitWidth + 20
                    implicitHeight: 28
                    Text { id: addPcLbl; anchors.centerIn: parent; text: "+ Adicionar PC"; color: colWhite; font.pixelSize: 11; font.bold: true }
                    MouseArea {
                        id: addPcMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: addPcDialog.open()
                    }
                }
            }
        }

        // Main Workspace
        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 0

            // Left Sidebar
            Rectangle {
                Layout.fillHeight: true
                Layout.preferredWidth: 204
                color: "#B8080D17"
                Rectangle { anchors.top: parent.top; anchors.bottom: parent.bottom; anchors.right: parent.right; width: 1; color: "#1E293B" }

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 14
                    spacing: 6

                    Text {
                        text: "NAVEGAÇÃO"
                        color: colDim
                        font.pixelSize: 10
                        font.bold: true
                        font.letterSpacing: 1.4
                        leftPadding: 10
                        bottomPadding: 4
                    }

                    Repeater {
                        model: [
                            { key: "home",    label: "Início" },
                            { key: "library", label: "Biblioteca" },
                            { key: "quality", label: "Qualidade" },
                            { key: "net",     label: "Teste de Rede" },
                            { key: "hud",     label: "Overlay HUD" }
                        ]
                        delegate: Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 40
                            radius: 10
                            readonly property bool isAct: root.activeTab === modelData.key
                            color: isAct ? "#2622D3EE" : (navMouse.containsMouse ? "#12FFFFFF" : "transparent")
                            border.color: isAct ? "#6622D3EE" : "transparent"
                            border.width: 1

                            Rectangle {
                                visible: isAct
                                width: 3; radius: 2
                                anchors.left: parent.left; anchors.top: parent.top; anchors.bottom: parent.bottom
                                anchors.topMargin: 8; anchors.bottomMargin: 8
                                color: colCyan
                            }

                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.left: parent.left
                                anchors.leftMargin: 16
                                text: modelData.label
                                color: isAct ? colWhite : (navMouse.containsMouse ? "#E2E8F0" : colMuted)
                                font.pixelSize: 13
                                font.bold: isAct
                            }

                            MouseArea {
                                id: navMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.activeTab = modelData.key
                            }
                        }
                    }

                    Item { Layout.fillHeight: true }

                    // Sidebar Status Card
                    Rectangle {
                        Layout.fillWidth: true
                        radius: 11
                        color: "#B810182A"
                        border.color: "#38647EAC"
                        border.width: 1
                        implicitHeight: sideCol.implicitHeight + 20

                        ColumnLayout {
                            id: sideCol
                            anchors.fill: parent
                            anchors.margins: 10
                            spacing: 6

                            RowLayout {
                                Layout.fillWidth: true
                                Text { text: "Codec ativo"; color: colMuted; font.pixelSize: 11; Layout.fillWidth: true }
                                Text { text: activeCodecLabel(); color: colCyanText; font.pixelSize: 11; font.bold: true }
                            }
                            RowLayout {
                                Layout.fillWidth: true
                                Text { text: "Saída PC"; color: colMuted; font.pixelSize: 11; Layout.fillWidth: true }
                                Text {
                                    text: (StreamingPreferences.followDisplayResolution ? "Auto" : (StreamingPreferences.height + "p"))
                                          + (StreamingPreferences.enableHdr ? " · HDR" : "")
                                    color: colAmberText; font.pixelSize: 11; font.bold: true
                                }
                            }
                            Rectangle { Layout.fillWidth: true; height: 1; color: "#2694A3B8" }
                            RowLayout {
                                Layout.fillWidth: true
                                Text { text: "UDP 48100"; color: colDim; font.pixelSize: 10; Layout.fillWidth: true }
                                Text {
                                    text: EclipseNetTest.helperMissing ? "Sem helper" : "Solaris"
                                    color: EclipseNetTest.helperMissing ? colAmberText : colGreen
                                    font.pixelSize: 10; font.bold: true
                                }
                            }
                            Rectangle { Layout.fillWidth: true; height: 1; color: "#2694A3B8" }
                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: 28
                                radius: 7
                                color: updMa.containsMouse ? "#2622D3EE" : "#14FFFFFF"
                                border.color: EclipseUpdater.updateAvailable ? colAmber : "#3094A3B8"
                                border.width: 1
                                Text {
                                    anchors.centerIn: parent
                                    text: EclipseUpdater.checking ? "Verificando..."
                                          : EclipseUpdater.updateAvailable ? ("Atualizar → v" + EclipseUpdater.latestVersion)
                                          : ("Atualizações (v" + EclipseUpdater.currentVersion + ")")
                                    color: EclipseUpdater.updateAvailable ? colAmberText : colCyanText
                                    font.pixelSize: 10
                                    font.bold: true
                                }
                                MouseArea {
                                    id: updMa
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        if (EclipseUpdater.updateAvailable && !EclipseUpdater.checking) {
                                            EclipseUpdater.dialogOpen = true
                                        } else {
                                            EclipseUpdater.checkForUpdates(true)
                                        }
                                    }
                                }
                            }
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 6
                                Rectangle {
                                    width: 14; height: 14; radius: 4
                                    color: EclipseUpdater.autoCheckEnabled ? "#3322D3EE" : "#14FFFFFF"
                                    border.color: EclipseUpdater.autoCheckEnabled ? colCyan : colDim
                                    border.width: 1
                                    Text {
                                        anchors.centerIn: parent
                                        text: EclipseUpdater.autoCheckEnabled ? "✓" : ""
                                        color: colCyanText; font.pixelSize: 10; font.bold: true
                                    }
                                    MouseArea {
                                        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                        onClicked: EclipseUpdater.autoCheckEnabled = !EclipseUpdater.autoCheckEnabled
                                    }
                                }
                                Text {
                                    text: "Verificar ao abrir"
                                    color: colDim; font.pixelSize: 10
                                    Layout.fillWidth: true
                                    MouseArea {
                                        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                        onClicked: EclipseUpdater.autoCheckEnabled = !EclipseUpdater.autoCheckEnabled
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // Right Active View
            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true

                // Subtle toast notice
                Rectangle {
                    id: shellNotice
                    property bool isError: false
                    property string message: ""
                    function show(msg, err) {
                        message = msg
                        isError = err
                        visible = true
                        noticeTimer.restart()
                    }
                    visible: false
                    z: 20
                    anchors.bottom: parent.bottom
                    anchors.right: parent.right
                    anchors.margins: 20
                    radius: 10
                    color: isError ? "#E645141A" : "#E60C2A24"
                    border.color: isError ? colRed : colGreen
                    border.width: 1
                    implicitWidth: noticeTxt.implicitWidth + 28
                    implicitHeight: 36
                    Text { id: noticeTxt; anchors.centerIn: parent; text: shellNotice.message; color: colWhite; font.pixelSize: 12; font.bold: true }
                    Timer { id: noticeTimer; interval: 3200; onTriggered: shellNotice.visible = false }
                }

                // === TAB 1: INÍCIO ===
                Item {
                    anchors.fill: parent
                    anchors.margins: 24
                    visible: root.activeTab === "home"

                    ColumnLayout {
                        anchors.fill: parent
                        spacing: 20

                        // Host switcher pills if >1 PC
                        Row {
                            visible: root.pcCount > 1
                            spacing: 8
                            Repeater {
                                model: pcModel
                                delegate: Rectangle {
                                    radius: 12
                                    color: root.selectedPcIndex === index ? "#2622D3EE" : "#14FFFFFF"
                                    border.color: root.selectedPcIndex === index ? colCyan : "#3094A3B8"
                                    border.width: 1
                                    implicitWidth: hTxt.implicitWidth + 20
                                    implicitHeight: 28
                                    Text { id: hTxt; anchors.centerIn: parent; text: model.name; color: colWhite; font.pixelSize: 11; font.bold: root.selectedPcIndex === index }
                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: { root.selectedPcIndex = index; root.refreshPcSummary() }
                                    }
                                }
                            }
                        }

                        // Hero Solaris Card
                        Rectangle {
                            Layout.fillWidth: true
                            radius: 16
                            color: "#DC111A2C"
                            border.color: "#44647EAC"
                            border.width: 1
                            implicitHeight: 176

                            // Cyan -> Amber top accent
                            Rectangle {
                                anchors.top: parent.top; anchors.left: parent.left; anchors.right: parent.right
                                anchors.leftMargin: 18; anchors.rightMargin: 18
                                height: 2.5; radius: 2
                                gradient: Gradient {
                                    orientation: Gradient.Horizontal
                                    GradientStop { position: 0.0; color: "#22D3EE" }
                                    GradientStop { position: 0.55; color: "#38BDF8" }
                                    GradientStop { position: 1.0; color: "#F59E0B" }
                                }
                            }

                            ColumnLayout {
                                anchors.fill: parent
                                anchors.margins: 22
                                spacing: 10

                                RowLayout {
                                    Layout.fillWidth: true
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 4

                                        Row {
                                            spacing: 8
                                            Rectangle {
                                                radius: 10; color: "#28F59E0B"; border.color: "#60F59E0B"; border.width: 1
                                                implicitWidth: sbTxt.implicitWidth + 14; implicitHeight: 22
                                                Text { id: sbTxt; anchors.centerIn: parent; text: "SOLARIS HOST"; color: colAmberText; font.pixelSize: 10; font.bold: true }
                                            }
                                            Text {
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: hasPc ? (pcAddress + (pcOnline ? " · Online" : " · Offline")) : "Aguardando descoberta na rede..."
                                                color: colMuted; font.pixelSize: 12
                                            }
                                        }

                                        Text {
                                            text: !hasPc ? "Adicione seu PC Host"
                                                : (!pcOnline ? pcName + " — Desligado"
                                                : (!pcPaired ? pcName + " — Precisa parear"
                                                : pcName + " — Pronto para jogar"))
                                            color: colWhite; font.pixelSize: 24; font.bold: true
                                        }
                                        Text {
                                            text: "Display virtual automático · PyroWave / HEVC HDR10 / AV1 · DualSense nativo"
                                            color: colMuted; font.pixelSize: 12
                                        }
                                    }

                                    Item { Layout.fillWidth: true }

                                    ColumnLayout {
                                        visible: hasPc && pcOnline
                                        Layout.fillWidth: false
                                        Layout.alignment: Qt.AlignRight | Qt.AlignTop
                                        spacing: 2
                                        Text {
                                            Layout.alignment: Qt.AlignRight
                                            text: EclipseNetTest.pingMs > 0 ? Math.round(EclipseNetTest.pingMs) + " ms" : "LAN"
                                            color: "#38E0F4"; font.pixelSize: 26; font.bold: true
                                        }
                                        Text {
                                            Layout.alignment: Qt.AlignRight
                                            text: EclipseNetTest.bandwidthMbps > 0 ? Math.round(EclipseNetTest.bandwidthMbps) + " Mbps" : "Pronto"
                                            color: colGreen; font.pixelSize: 11; font.bold: true
                                        }
                                    }
                                }

                                Item { Layout.fillHeight: true }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 10

                                    // Primary CTA
                                    Rectangle {
                                        radius: 10
                                        implicitWidth: ctaLbl.implicitWidth + 32
                                        implicitHeight: 38
                                        gradient: Gradient {
                                            orientation: Gradient.Horizontal
                                            GradientStop { position: 0.0; color: "#22D3EE" }
                                            GradientStop { position: 1.0; color: "#38BDF8" }
                                        }
                                        Text {
                                            id: ctaLbl
                                            anchors.centerIn: parent
                                            text: !hasPc ? "+ Adicionar PC"
                                                : (!pcOnline ? (pcWakeable ? "Acordar PC (WOL)" : "Offline")
                                                : (!pcPaired ? "Parear com PIN" : "▶  Abrir Playnite"))
                                            color: "#05131A"; font.pixelSize: 13; font.bold: true
                                        }
                                        MouseArea {
                                            anchors.fill: parent
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                if (!hasPc) addPcDialog.open()
                                                else if (!pcOnline) { if (pcWakeable) pcModel.wakeComputer(selectedPcIndex) }
                                                else if (!pcPaired) startPairing()
                                                else launchByKeyword("playnite")
                                            }
                                        }
                                    }

                                    // Secondary Desktop Button
                                    Rectangle {
                                        visible: hasPc && pcOnline && pcPaired
                                        radius: 10
                                        color: dkMouse.containsMouse ? "#20FFFFFF" : "#12FFFFFF"
                                        border.color: "#4494A3B8"; border.width: 1
                                        implicitWidth: dkLbl.implicitWidth + 28
                                        implicitHeight: 38
                                        Text { id: dkLbl; anchors.centerIn: parent; text: "Abrir Desktop"; color: colWhite; font.pixelSize: 13; font.bold: true }
                                        MouseArea {
                                            id: dkMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                            onClicked: launchByKeyword("desktop")
                                        }
                                    }

                                    Item { Layout.fillWidth: true }

                                    // Test Network Amber Button
                                    Rectangle {
                                        radius: 10
                                        color: tnMouse.containsMouse ? "#30F59E0B" : "#1FF59E0B"
                                        border.color: "#55F59E0B"; border.width: 1
                                        implicitWidth: tnLbl.implicitWidth + 24
                                        implicitHeight: 38
                                        Text { id: tnLbl; anchors.centerIn: parent; text: "Testar Rede"; color: colAmberText; font.pixelSize: 12; font.bold: true }
                                        MouseArea {
                                            id: tnMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                            onClicked: root.activeTab = "net"
                                        }
                                    }
                                }
                            }
                        }

                        // Quick Access Cards
                        RowLayout {
                            Layout.fillWidth: true
                            Text { text: "ACESSO RÁPIDO"; color: colMuted; font.pixelSize: 11; font.bold: true; font.letterSpacing: 1.0; Layout.fillWidth: true }
                            Text {
                                text: "Ver biblioteca →"
                                color: "#38BDF8"; font.pixelSize: 12; font.bold: true
                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.activeTab = "library" }
                            }
                        }

                        GridLayout {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            columns: 3
                            columnSpacing: 14
                            rowSpacing: 14

                            Repeater {
                                model: (hasPc && pcOnline && pcPaired && appCountVisible > 0)
                                    ? Math.min(3, appCountVisible) : 0
                                delegate: Rectangle {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 148
                                    radius: 14
                                    border.color: qMouse.containsMouse ? colCyan : "#3C647EAC"
                                    border.width: qMouse.containsMouse ? 2 : 1
                                    gradient: Gradient {
                                        GradientStop { position: 0.0; color: posterGradientColor(appRoleValue(appModelVisible, index, 0), true) }
                                        GradientStop { position: 1.0; color: "#0E1525" }
                                    }
                                    ColumnLayout {
                                        anchors.fill: parent
                                        anchors.margins: 16
                                        Row {
                                            spacing: 6
                                            Rectangle {
                                                radius: 8; color: "#2822D3EE"; border.color: "#5522D3EE"; border.width: 1
                                                implicitWidth: qcTxt.implicitWidth + 12; implicitHeight: 20
                                                Text { id: qcTxt; anchors.centerIn: parent; text: activeCodecLabel(); color: colCyanText; font.pixelSize: 10; font.bold: true }
                                            }
                                            Rectangle {
                                                visible: StreamingPreferences.enableHdr
                                                radius: 8; color: "#28F59E0B"; border.color: "#55F59E0B"; border.width: 1
                                                implicitWidth: qhTxt.implicitWidth + 12; implicitHeight: 20
                                                Text { id: qhTxt; anchors.centerIn: parent; text: "HDR"; color: colAmberText; font.pixelSize: 10; font.bold: true }
                                            }
                                        }
                                        Item { Layout.fillHeight: true }
                                        Text { text: appRoleValue(appModelVisible, index, 0) || ""; color: colWhite; font.pixelSize: 16; font.bold: true }
                                        Text { text: "Clique para iniciar"; color: "#CBD5E1"; font.pixelSize: 11 }
                                    }
                                    MouseArea {
                                        id: qMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                        onClicked: launchAppAt(appModelVisible, index)
                                    }
                                }
                            }
                        }

                        Item { Layout.fillHeight: true }

                        // Footer hints
                        Rectangle { Layout.fillWidth: true; height: 1; color: "#1E293B" }
                        RowLayout {
                            Layout.fillWidth: true
                            Text { text: "Ctrl+Alt+Shift+S  Alternar Overlay   ·   Ctrl+Alt+Shift+Q  Encerrar Stream"; color: colDim; font.pixelSize: 11; Layout.fillWidth: true }
                            Text { text: "Eclipse Portátil · Configurações salvas nesta pasta"; color: colDim; font.pixelSize: 11 }
                        }
                    }
                }

                // === TAB 2: BIBLIOTECA ===
                Item {
                    anchors.fill: parent
                    anchors.margins: 24
                    visible: root.activeTab === "library"

                    ColumnLayout {
                        anchors.fill: parent
                        spacing: 16

                        RowLayout {
                            Layout.fillWidth: true
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2
                                Text { text: "Biblioteca" + (hasPc ? " — " + pcName : ""); color: colWhite; font.pixelSize: 19; font.bold: true }
                                Text { text: "Inicie um app em 1 clique ou oculte itens que você não usa no dia a dia."; color: colMuted; font.pixelSize: 12 }
                            }
                            Row {
                                spacing: 8
                                Rectangle {
                                    radius: 9
                                    color: !showHiddenApps ? "#2622D3EE" : "#14FFFFFF"
                                    border.color: !showHiddenApps ? colCyan : "#3094A3B8"; border.width: 1
                                    implicitWidth: vTabLbl.implicitWidth + 20; implicitHeight: 30
                                    Text { id: vTabLbl; anchors.centerIn: parent; text: "Visíveis (" + appCountVisible + ")"; color: !showHiddenApps ? colCyanText : colMuted; font.pixelSize: 11; font.bold: true }
                                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: showHiddenApps = false }
                                }
                                Rectangle {
                                    radius: 9
                                    color: showHiddenApps ? "#26F59E0B" : "#14FFFFFF"
                                    border.color: showHiddenApps ? colAmber : "#3094A3B8"; border.width: 1
                                    implicitWidth: hTabLbl.implicitWidth + 20; implicitHeight: 30
                                    Text { id: hTabLbl; anchors.centerIn: parent; text: "Todos (" + (appCountVisible + appCountHidden) + ")"; color: showHiddenApps ? colAmberText : colMuted; font.pixelSize: 11; font.bold: true }
                                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: showHiddenApps = true }
                                }
                            }
                        }

                        GridView {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            clip: true
                            cellWidth: 232
                            cellHeight: 210
                            model: showHiddenApps ? appModelHidden : appModelVisible

                            delegate: Item {
                                width: 218; height: 194
                                readonly property bool isHiddenItem: Boolean(model.hidden)
                                readonly property bool isRunningItem: Boolean(model.running)

                                Rectangle {
                                    anchors.fill: parent
                                    radius: 14
                                    border.color: cardMouse.containsMouse ? colCyan : "#3E647EAC"
                                    border.width: cardMouse.containsMouse ? 2 : 1
                                    gradient: Gradient {
                                        GradientStop { position: 0.0; color: posterGradientColor(model.name, true) }
                                        GradientStop { position: 1.0; color: "#0B111E" }
                                    }

                                    // Optional boxart faded subtly behind title
                                    Image {
                                        anchors.fill: parent
                                        source: model.boxart || ""
                                        fillMode: Image.PreserveAspectCrop
                                        opacity: model.boxart ? 0.42 : 0.0
                                        smooth: true
                                    }

                                    Rectangle {
                                        anchors.fill: parent
                                        radius: 14
                                        gradient: Gradient {
                                            GradientStop { position: 0.0; color: "#330B111E" }
                                            GradientStop { position: 1.0; color: "#E6070A12" }
                                        }
                                    }

                                    MouseArea {
                                        id: cardMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: launchAppAt(showHiddenApps ? appModelHidden : appModelVisible, index)
                                    }

                                    // Top tags & hide toggle
                                    RowLayout {
                                        anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                                        anchors.margins: 12
                                        Rectangle {
                                            visible: isRunningItem
                                            radius: 8; color: "#304ADE80"; border.color: colGreen; border.width: 1
                                            implicitWidth: rnLbl.implicitWidth + 12; implicitHeight: 20
                                            Text { id: rnLbl; anchors.centerIn: parent; text: "Em execução"; color: colGreen; font.pixelSize: 10; font.bold: true }
                                        }
                                        Rectangle {
                                            visible: !isRunningItem && isHiddenItem
                                            radius: 8; color: "#30F59E0B"; border.color: colAmber; border.width: 1
                                            implicitWidth: hdLbl.implicitWidth + 12; implicitHeight: 20
                                            Text { id: hdLbl; anchors.centerIn: parent; text: "Oculto"; color: colAmberText; font.pixelSize: 10; font.bold: true }
                                        }
                                        Item { Layout.fillWidth: true }
                                        Rectangle {
                                            radius: 8
                                            color: eyeMouse.containsMouse ? "#55000000" : "#33000000"
                                            border.color: "#4494A3B8"; border.width: 1
                                            implicitWidth: eyeLbl.implicitWidth + 12; implicitHeight: 22
                                            Text { id: eyeLbl; anchors.centerIn: parent; text: isHiddenItem ? "Mostrar" : "Ocultar"; color: "#E2E8F0"; font.pixelSize: 10 }
                                            MouseArea {
                                                id: eyeMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                                onClicked: {
                                                    var m = showHiddenApps ? appModelHidden : appModelVisible
                                                    m.setAppHidden(index, !isHiddenItem)
                                                    root.refreshApps(true)
                                                }
                                            }
                                        }
                                    }

                                    Column {
                                        anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                                        anchors.margins: 14
                                        spacing: 2
                                        Text { text: model.name || ""; color: colWhite; font.pixelSize: 15; font.bold: true; elide: Text.ElideRight; width: parent.width }
                                        Text { text: isRunningItem ? "Clique para voltar ao jogo" : "Clique para iniciar"; color: "#CBD5E1"; font.pixelSize: 11 }
                                    }
                                }
                            }
                        }
                    }
                }

                // === TAB 3: QUALIDADE & CODECS ===
                Item {
                    anchors.fill: parent
                    anchors.margins: 24
                    visible: root.activeTab === "quality"

                    ColumnLayout {
                        anchors.fill: parent
                        spacing: 16

                        RowLayout {
                            Layout.fillWidth: true
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2
                                Text { text: "Qualidade & Codecs"; color: colWhite; font.pixelSize: 19; font.bold: true }
                                Text { text: "Perfis prontos em 1 clique — sem menus confusos."; color: colMuted; font.pixelSize: 12 }
                            }
                            Rectangle {
                                radius: 10; color: "#2222D3EE"; border.color: "#5522D3EE"; border.width: 1
                                implicitWidth: psLbl.implicitWidth + 18; implicitHeight: 28
                                Text { id: psLbl; anchors.centerIn: parent; text: presetSummary(); color: colCyanText; font.pixelSize: 11; font.bold: true }
                            }
                        }

                        GridLayout {
                            Layout.fillWidth: true
                            columns: 2
                            columnSpacing: 14
                            rowSpacing: 14

                            Repeater {
                                model: [
                                    { key: "pyro",   title: "PyroWave LAN Ultra",     badge: "Cabo",  amber: false, desc: "Latência mínima (<1 ms) · até 500 Mbps · sem engasgos" },
                                    { key: "cinema", title: "4K HDR Cinema",          badge: "HDR10", amber: true,  desc: "HEVC 10-bit · 120 Mbps · máxima nitidez" },
                                    { key: "comp",   title: "120+ FPS Competitivo",   badge: "VRR",   amber: false, desc: "VRR Baixa Latência · iguala taxa Hz do monitor" },
                                    { key: "wifi",   title: "Wi-Fi / Notebook",       badge: "Leve",  amber: false, desc: "HEVC 40 Mbps · estável em Wi-Fi 5G / 6G" }
                                ]
                                delegate: Rectangle {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 96
                                    radius: 14
                                    readonly property bool sel: root.activePreset === modelData.key
                                    color: sel ? (modelData.amber ? "#38F59E0B" : "#2E0E3A4E") : (pMouse.containsMouse ? "#C8142038" : "#B80F1728")
                                    border.color: sel ? (modelData.amber ? colAmber : colCyan) : (pMouse.containsMouse ? "#6622D3EE" : "#3C647EAC")
                                    border.width: sel ? 2 : 1

                                    ColumnLayout {
                                        anchors.fill: parent
                                        anchors.margins: 16
                                        spacing: 6
                                        RowLayout {
                                            Layout.fillWidth: true
                                            Text { text: modelData.title; color: colWhite; font.pixelSize: 14; font.bold: true; Layout.fillWidth: true }
                                            Rectangle {
                                                radius: 8
                                                color: modelData.amber ? "#2AF59E0B" : "#2422D3EE"
                                                border.color: modelData.amber ? "#60F59E0B" : "#5522D3EE"
                                                border.width: 1
                                                implicitWidth: bdTxt.implicitWidth + 14; implicitHeight: 20
                                                Text { id: bdTxt; anchors.centerIn: parent; text: modelData.badge; color: modelData.amber ? colAmberText : colCyanText; font.pixelSize: 10; font.bold: true }
                                            }
                                        }
                                        Text { text: modelData.desc; color: "#CBD5E1"; font.pixelSize: 12; wrapMode: Text.WordWrap; Layout.fillWidth: true }
                                    }
                                    MouseArea {
                                        id: pMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                        onClicked: applyPreset(modelData.key)
                                    }
                                }
                            }
                        }

                        // Toggles panel
                        Rectangle {
                            Layout.fillWidth: true
                            radius: 14
                            color: "#B80F1728"
                            border.color: "#36647EAC"
                            border.width: 1
                            implicitHeight: 116

                            GridLayout {
                                anchors.fill: parent
                                anchors.margins: 18
                                columns: 2
                                columnSpacing: 32
                                rowSpacing: 14

                                // Switch helper inline rows
                                RowLayout {
                                    Layout.fillWidth: true
                                    Text { text: "Resolução e Hz do monitor"; color: colWhite; font.pixelSize: 13; Layout.fillWidth: true }
                                    Rectangle {
                                        width: 40; height: 22; radius: 11
                                        color: StreamingPreferences.followDisplayResolution ? "#06B6D4" : "#334155"
                                        Rectangle { width: 16; height: 16; radius: 8; color: "#fff"; y: 3; x: StreamingPreferences.followDisplayResolution ? 21 : 3; Behavior on x { NumberAnimation { duration: 120 } } }
                                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { StreamingPreferences.followDisplayResolution = !StreamingPreferences.followDisplayResolution; StreamingPreferences.followDisplayFps = StreamingPreferences.followDisplayResolution; StreamingPreferences.save() } }
                                    }
                                }
                                RowLayout {
                                    Layout.fillWidth: true
                                    Text { text: "HDR10 (10-bit)"; color: colWhite; font.pixelSize: 13; Layout.fillWidth: true }
                                    Rectangle {
                                        width: 40; height: 22; radius: 11
                                        color: StreamingPreferences.enableHdr ? "#F59E0B" : "#334155"
                                        Rectangle { width: 16; height: 16; radius: 8; color: "#fff"; y: 3; x: StreamingPreferences.enableHdr ? 21 : 3; Behavior on x { NumberAnimation { duration: 120 } } }
                                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { StreamingPreferences.enableHdr = !StreamingPreferences.enableHdr; StreamingPreferences.save() } }
                                    }
                                }
                                RowLayout {
                                    Layout.fillWidth: true
                                    Text { text: "VRR Baixa Latência"; color: colWhite; font.pixelSize: 13; Layout.fillWidth: true }
                                    Rectangle {
                                        width: 40; height: 22; radius: 11
                                        color: StreamingPreferences.enableVrr ? "#06B6D4" : "#334155"
                                        Rectangle { width: 16; height: 16; radius: 8; color: "#fff"; y: 3; x: StreamingPreferences.enableVrr ? 21 : 3; Behavior on x { NumberAnimation { duration: 120 } } }
                                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { StreamingPreferences.enableVrr = !StreamingPreferences.enableVrr; StreamingPreferences.ultraLowLatencyVrr = StreamingPreferences.enableVrr; StreamingPreferences.save() } }
                                    }
                                }
                                RowLayout {
                                    Layout.fillWidth: true
                                    Text { text: "Avisos de limite de rede"; color: colWhite; font.pixelSize: 13; Layout.fillWidth: true }
                                    Rectangle {
                                        width: 40; height: 22; radius: 11
                                        color: StreamingPreferences.connectionWarnings ? "#06B6D4" : "#334155"
                                        Rectangle { width: 16; height: 16; radius: 8; color: "#fff"; y: 3; x: StreamingPreferences.connectionWarnings ? 21 : 3; Behavior on x { NumberAnimation { duration: 120 } } }
                                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { StreamingPreferences.connectionWarnings = !StreamingPreferences.connectionWarnings; StreamingPreferences.save() } }
                                    }
                                }
                            }
                        }

                        Item { Layout.fillHeight: true }

                        RowLayout {
                            Layout.fillWidth: true
                            Item { Layout.fillWidth: true }
                            Rectangle {
                                radius: 10
                                color: advMouse.containsMouse ? "#20FFFFFF" : "#12FFFFFF"
                                border.color: "#4494A3B8"; border.width: 1
                                implicitWidth: advLbl.implicitWidth + 28; implicitHeight: 34
                                Text { id: advLbl; anchors.centerIn: parent; text: "Ajustes técnicos avançados…"; color: "#CBD5E1"; font.pixelSize: 12; font.bold: true }
                                MouseArea {
                                    id: advMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        var c = Qt.createComponent("qrc:/gui/SettingsView.qml")
                                        stackView.push(c.createObject(stackView))
                                    }
                                }
                            }
                        }
                    }
                }

                // === TAB 4: TESTE DE REDE (UDP 48100) ===
                Item {
                    anchors.fill: parent
                    anchors.margins: 24
                    visible: root.activeTab === "net"

                    ColumnLayout {
                        anchors.fill: parent
                        spacing: 16

                        RowLayout {
                            Layout.fillWidth: true
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2
                                Text { text: "Teste de Rede — Solaris (UDP 48100)"; color: colWhite; font.pixelSize: 19; font.bold: true }
                                Text { text: "Mede ping real, jitter, perda e banda útil até o seu PC host."; color: colMuted; font.pixelSize: 12 }
                            }
                            TextField {
                                id: netHostInput
                                placeholderText: "IP do Solaris"
                                text: root.pcAddress
                                Layout.preferredWidth: 168
                                color: colWhite
                                font.pixelSize: 12
                            }
                            Rectangle {
                                radius: 10
                                implicitWidth: ntBtnLbl.implicitWidth + 28; implicitHeight: 36
                                gradient: Gradient {
                                    orientation: Gradient.Horizontal
                                    GradientStop { position: 0.0; color: "#F59E0B" }
                                    GradientStop { position: 1.0; color: "#FBBF24" }
                                }
                                Text {
                                    id: ntBtnLbl; anchors.centerIn: parent
                                    text: EclipseNetTest.running ? "Cancelar" : "Testar Agora"
                                    color: "#0A0E17"; font.pixelSize: 12; font.bold: true
                                }
                                MouseArea {
                                    anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        if (EclipseNetTest.running) {
                                            EclipseNetTest.cancel()
                                        } else {
                                            var target = netHostInput.text.trim() || root.pcAddress
                                            if (target) EclipseNetTest.start(target)
                                        }
                                    }
                                }
                            }
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            radius: 14
                            color: "#DC111A2C"
                            border.color: "#44647EAC"; border.width: 1
                            implicitHeight: 166

                            ColumnLayout {
                                anchors.fill: parent
                                anchors.margins: 18
                                spacing: 12

                                RowLayout {
                                    Layout.fillWidth: true
                                    Text {
                                        Layout.fillWidth: true
                                        text: EclipseNetTest.statusMessage
                                        color: EclipseNetTest.helperMissing ? colAmberText : (EclipseNetTest.phase === "done" ? colGreen : colWhite)
                                        font.pixelSize: 13; font.bold: true
                                    }
                                    Text {
                                        text: EclipseNetTest.progress + "%"
                                        color: colCyanText; font.pixelSize: 13; font.bold: true
                                    }
                                }

                                Rectangle {
                                    Layout.fillWidth: true; height: 8; radius: 4; color: "#1E293B"
                                    Rectangle {
                                        width: parent.width * (EclipseNetTest.progress / 100.0)
                                        height: parent.height; radius: 4
                                        gradient: Gradient {
                                            orientation: Gradient.Horizontal
                                            GradientStop { position: 0.0; color: "#22D3EE" }
                                            GradientStop { position: 1.0; color: "#4ADE80" }
                                        }
                                        Behavior on width { NumberAnimation { duration: 120 } }
                                    }
                                }

                                GridLayout {
                                    Layout.fillWidth: true
                                    columns: 4
                                    columnSpacing: 12
                                    Repeater {
                                        model: [
                                            { k: "PING",   v: EclipseNetTest.pingMs > 0 ? EclipseNetTest.pingMs.toFixed(1) + " ms" : "--", s: "UDP 48100", c: colWhite },
                                            { k: "JITTER", v: EclipseNetTest.pingMs > 0 ? EclipseNetTest.jitterMs.toFixed(1) + " ms" : "--", s: "Variação", c: colWhite },
                                            { k: "PERDA",  v: EclipseNetTest.totalPackets > 0 ? EclipseNetTest.lossPct.toFixed(1) + "%" : "--", s: EclipseNetTest.receivedPackets + "/" + EclipseNetTest.totalPackets + " pkts", c: EclipseNetTest.lossPct > 1.0 ? colRed : colGreen },
                                            { k: "BANDA",  v: EclipseNetTest.bandwidthMbps > 0 ? Math.round(EclipseNetTest.bandwidthMbps) + " Mbps" : "--", s: EclipseNetTest.bandwidthMbps >= 200 ? "PyroWave OK" : "HEVC / H.264", c: colCyan }
                                        ]
                                        delegate: Rectangle {
                                            Layout.fillWidth: true; Layout.preferredHeight: 80; radius: 10
                                            color: "#D8162138"; border.color: "#A034486C"; border.width: 1
                                            Column {
                                                anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter; anchors.leftMargin: 12; spacing: 3
                                                Text { text: modelData.k; color: colMuted; font.pixelSize: 10; font.bold: true }
                                                Text { text: modelData.v; color: modelData.c; font.pixelSize: 18; font.bold: true }
                                                Text { text: modelData.s; color: colMuted; font.pixelSize: 10 }
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        Rectangle {
                            visible: EclipseNetTest.recommendedBitrateMbps > 0
                            Layout.fillWidth: true; radius: 11; color: "#B80F1728"; border.color: "#4422D3EE"; border.width: 1; implicitHeight: 46
                            RowLayout {
                                anchors.fill: parent; anchors.leftMargin: 16; anchors.rightMargin: 16
                                Text { Layout.fillWidth: true; text: "Recomendação: " + EclipseNetTest.recommendationText; color: colWhite; font.pixelSize: 12 }
                                Text {
                                    text: "Aplicar perfil →"; color: colCyanText; font.pixelSize: 12; font.bold: true
                                    MouseArea {
                                        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            if (EclipseNetTest.recommendedBitrateMbps >= 200) applyPreset("pyro")
                                            else if (EclipseNetTest.recommendedBitrateMbps >= 100) applyPreset("cinema")
                                            else applyPreset("wifi")
                                            root.activeTab = "quality"
                                        }
                                    }
                                }
                            }
                        }
                        Item { Layout.fillHeight: true }
                    }
                }

                // === TAB 5: OVERLAY HUD ===
                Item {
                    anchors.fill: parent
                    anchors.margins: 24
                    visible: root.activeTab === "hud"

                    ColumnLayout {
                        anchors.fill: parent
                        spacing: 14

                        RowLayout {
                            Layout.fillWidth: true
                            ColumnLayout {
                                Layout.fillWidth: true; spacing: 2
                                Text { text: "Overlay Translúcido em Jogo"; color: colWhite; font.pixelSize: 19; font.bold: true }
                                Text { text: "Compacto sempre centralizado no topo. Pressione Ctrl+Alt+Shift+S em jogo para alternar."; color: colMuted; font.pixelSize: 12 }
                            }

                            Row {
                                spacing: 8
                                Repeater {
                                    model: [
                                        { lvl: 2, lbl: "Compacto" },
                                        { lvl: 3, lbl: "Detalhado" },
                                        { lvl: 1, lbl: "Mínimo" }
                                    ]
                                    delegate: Rectangle {
                                        readonly property bool sel: EclipseNetTest.eclipseHudLevel === modelData.lvl
                                        radius: 9
                                        color: sel ? "#2822D3EE" : "#14FFFFFF"
                                        border.color: sel ? colCyan : "#4494A3B8"; border.width: 1
                                        implicitWidth: hlTxt.implicitWidth + 22; implicitHeight: 32
                                        Text { id: hlTxt; anchors.centerIn: parent; text: modelData.lbl; color: sel ? colCyanText : colMuted; font.pixelSize: 12; font.bold: sel }
                                        MouseArea {
                                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                EclipseNetTest.eclipseHudLevel = modelData.lvl
                                                StreamingPreferences.showPerformanceOverlay = true
                                                StreamingPreferences.save()
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // Simulated Game Viewport Preview
                        Rectangle {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            radius: 14
                            clip: true
                            border.color: "#3C647EAC"; border.width: 1
                            gradient: Gradient {
                                GradientStop { position: 0.0; color: "#3A5B82" }
                                GradientStop { position: 0.48; color: "#6A94BE" }
                                GradientStop { position: 0.50; color: "#263143" }
                                GradientStop { position: 1.0; color: "#121722" }
                            }

                            // Compact (Centered top!)
                            Rectangle {
                                visible: EclipseNetTest.eclipseHudLevel === 2
                                anchors.top: parent.top; anchors.topMargin: 18
                                anchors.horizontalCenter: parent.horizontalCenter
                                radius: 13
                                color: "#E60B111E"
                                border.color: "#C0445C86"; border.width: 1
                                implicitWidth: cRow.implicitWidth + 28; implicitHeight: 40
                                Row {
                                    id: cRow; anchors.centerIn: parent; spacing: 11
                                    Rectangle { anchors.verticalCenter: parent.verticalCenter; width: 8; height: 8; radius: 4; color: colGreen }
                                    Text { text: "120 FPS"; color: colWhite; font.pixelSize: 13; font.bold: true }
                                    Rectangle { width: 1; height: 15; color: "#80475F8A"; anchors.verticalCenter: parent.verticalCenter }
                                    Text { text: "500 Mbps"; color: colWhite; font.pixelSize: 13; font.bold: true }
                                    Rectangle { width: 1; height: 15; color: "#80475F8A"; anchors.verticalCenter: parent.verticalCenter }
                                    Text { text: "Rede 1 ms"; color: colWhite; font.pixelSize: 13; font.bold: true }
                                    Rectangle { width: 1; height: 15; color: "#80475F8A"; anchors.verticalCenter: parent.verticalCenter }
                                    Text { text: "Dec 0.5 ms"; color: colCyan; font.pixelSize: 13; font.bold: true }
                                    Rectangle { width: 1; height: 15; color: "#80475F8A"; anchors.verticalCenter: parent.verticalCenter }
                                    Text { text: "Perda 0.0%"; color: colGreen; font.pixelSize: 13; font.bold: true }
                                    Rectangle {
                                        radius: 10; color: "#E60E3A4E"; border.color: "#AF22D3EE"; border.width: 1
                                        implicitWidth: pcChip.implicitWidth + 14; implicitHeight: 22
                                        Text { id: pcChip; anchors.centerIn: parent; text: "PyroWave"; color: colCyanText; font.pixelSize: 10; font.bold: true }
                                    }
                                    Rectangle {
                                        radius: 10; color: "#E6482E0E"; border.color: "#B9F59E0B"; border.width: 1
                                        implicitWidth: hdChip.implicitWidth + 14; implicitHeight: 22
                                        Text { id: hdChip; anchors.centerIn: parent; text: "HDR"; color: colAmberText; font.pixelSize: 10; font.bold: true }
                                    }
                                }
                            }

                            // Detailed (Top-left 4 cards + curve placeholder)
                            Rectangle {
                                visible: EclipseNetTest.eclipseHudLevel === 3
                                anchors.top: parent.top; anchors.left: parent.left; anchors.margins: 18
                                width: 470; height: 192; radius: 15
                                color: "#E60B111E"; border.color: "#C0445C86"; border.width: 1
                                Rectangle {
                                    anchors.top: parent.top; anchors.left: parent.left; anchors.right: parent.right
                                    anchors.leftMargin: 16; anchors.rightMargin: 16; height: 2; color: colCyan
                                }
                                ColumnLayout {
                                    anchors.fill: parent; anchors.margins: 14; spacing: 8
                                    RowLayout {
                                        Layout.fillWidth: true
                                        Rectangle { width: 9; height: 9; radius: 5; color: colGreen }
                                        Text { text: "120.0"; color: colWhite; font.pixelSize: 26; font.bold: true }
                                        Text { text: "FPS"; color: colCyan; font.pixelSize: 10; font.bold: true }
                                        Item { Layout.fillWidth: true }
                                        Rectangle { radius: 9; color: "#E61C2842"; border.color: "#BE485C82"; border.width: 1; implicitWidth: 68; implicitHeight: 22; Text { anchors.centerIn: parent; text: "1440p 120Hz"; color: "#CBD5E1"; font.pixelSize: 9; font.bold: true } }
                                        Rectangle { radius: 9; color: "#E60E3A4E"; border.color: "#AF22D3EE"; border.width: 1; implicitWidth: 62; implicitHeight: 22; Text { anchors.centerIn: parent; text: "PyroWave"; color: colCyanText; font.pixelSize: 9; font.bold: true } }
                                        Rectangle { radius: 9; color: "#E6482E0E"; border.color: "#B9F59E0B"; border.width: 1; implicitWidth: 38; implicitHeight: 22; Text { anchors.centerIn: parent; text: "HDR"; color: colAmberText; font.pixelSize: 9; font.bold: true } }
                                    }
                                    GridLayout {
                                        Layout.fillWidth: true; columns: 4; columnSpacing: 8
                                        Repeater {
                                            model: [
                                                { k: "DECODE", v: "0.52 ms", s: "GPU 0.2 ms", c: colWhite },
                                                { k: "REDE",   v: "1 ms",    s: "jitter 0 ms", c: colWhite },
                                                { k: "BANDA",  v: "500 Mbps", s: "VRR ativo", c: colWhite },
                                                { k: "PERDA",  v: "0.0%",    s: "0 pacotes",  c: colGreen }
                                            ]
                                            delegate: Rectangle {
                                                Layout.fillWidth: true; Layout.preferredHeight: 54; radius: 9
                                                color: "#DE162138"; border.color: "#AF34486C"; border.width: 1
                                                Column {
                                                    anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter; anchors.leftMargin: 9; spacing: 2
                                                    Text { text: modelData.k; color: colMuted; font.pixelSize: 9; font.bold: true }
                                                    Text { text: modelData.v; color: modelData.c; font.pixelSize: 13; font.bold: true }
                                                    Text { text: modelData.s; color: colMuted; font.pixelSize: 9 }
                                                }
                                            }
                                        }
                                    }
                                    Rectangle {
                                        Layout.fillWidth: true; Layout.fillHeight: true; radius: 9
                                        color: "#C80A1120"; border.color: "#7832466B"; border.width: 1
                                        RowLayout {
                                            anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top; anchors.margins: 8
                                            Text { text: "FRAMETIME · 30 s"; color: colMuted; font.pixelSize: 9; font.bold: true; Layout.fillWidth: true }
                                            Text { text: "total ~2 ms"; color: colGreen; font.pixelSize: 9; font.bold: true }
                                        }
                                        Rectangle {
                                            anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                                            anchors.margins: 10; anchors.bottomMargin: 16; height: 2; radius: 1; color: colGreen
                                        }
                                    }
                                }
                            }

                            // Minimal (Top-left pill)
                            Rectangle {
                                visible: EclipseNetTest.eclipseHudLevel === 1
                                anchors.top: parent.top; anchors.left: parent.left; anchors.margins: 18
                                radius: 20
                                color: "#E60B111E"; border.color: "#C0445C86"; border.width: 1
                                implicitWidth: mRow.implicitWidth + 28; implicitHeight: 40
                                Row {
                                    id: mRow; anchors.centerIn: parent; spacing: 10
                                    Rectangle { anchors.verticalCenter: parent.verticalCenter; width: 8; height: 8; radius: 4; color: colGreen }
                                    Text { text: "120.0 FPS"; color: colWhite; font.pixelSize: 13; font.bold: true }
                                    Rectangle { width: 1; height: 15; color: "#80475F8A"; anchors.verticalCenter: parent.verticalCenter }
                                    Text { text: "~2 ms"; color: colWhite; font.pixelSize: 13; font.bold: true }
                                    Rectangle {
                                        radius: 10; color: "#E6482E0E"; border.color: "#B9F59E0B"; border.width: 1
                                        implicitWidth: 38; implicitHeight: 22
                                        Text { anchors.centerIn: parent; text: "HDR"; color: colAmberText; font.pixelSize: 10; font.bold: true }
                                    }
                                }
                            }

                            RowLayout {
                                anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.margins: 14
                                Rectangle {
                                    radius: 9; color: "#C8070A12"; border.color: "#4494A3B8"; border.width: 1
                                    implicitWidth: ovToggleLbl.implicitWidth + 24; implicitHeight: 30
                                    Text {
                                        id: ovToggleLbl; anchors.centerIn: parent
                                        text: StreamingPreferences.showPerformanceOverlay ? "Overlay ativo ao iniciar stream" : "Ativar overlay ao iniciar stream"
                                        color: StreamingPreferences.showPerformanceOverlay ? colGreen : colMuted
                                        font.pixelSize: 11; font.bold: true
                                    }
                                    MouseArea {
                                        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                        onClicked: { StreamingPreferences.showPerformanceOverlay = !StreamingPreferences.showPerformanceOverlay; StreamingPreferences.save() }
                                    }
                                }
                                Item { Layout.fillWidth: true }
                                Text { text: "Escala 2× automática em 4K · Render real D3D11/Vulkan"; color: "#CCFFFFFF"; font.pixelSize: 11 }
                            }
                        }
                    }
                }
            }
        }
    }

    Timer {
        id: updateStartupTimer
        interval: 1600
        repeat: false
        onTriggered: {
            if (EclipseUpdater.autoCheckEnabled) {
                EclipseUpdater.checkForUpdates(false)
            }
        }
    }

    Connections {
        target: EclipseUpdater
        function onChanged() {
            if (EclipseUpdater.statusNotice !== "") {
                shellNotice.show(EclipseUpdater.statusNotice, EclipseUpdater.statusIsError)
                EclipseUpdater.clearNotice()
            }
        }
    }

    // Pairing Modal Overlay
    Rectangle {
        visible: root.pairingOpen
        anchors.fill: parent
        color: "#AA000000"
        z: 30
        MouseArea { anchors.fill: parent }
        Rectangle {
            anchors.centerIn: parent
            width: 380; height: 242; radius: 16
            color: "#F00E1626"; border.color: colCyan; border.width: 2
            ColumnLayout {
                anchors.fill: parent; anchors.margins: 24; spacing: 10
                Text { text: "Parear com " + root.pcName; color: colWhite; font.pixelSize: 17; font.bold: true; Layout.alignment: Qt.AlignHCenter }
                Text { text: "Digite este PIN no painel do Solaris:"; color: colMuted; font.pixelSize: 12; Layout.alignment: Qt.AlignHCenter }
                Text { text: root.currentPin; color: colCyanText; font.pixelSize: 38; font.bold: true; font.letterSpacing: 8; Layout.alignment: Qt.AlignHCenter }
                Text { text: "Aguardando confirmação..."; color: colAmberText; font.pixelSize: 11; Layout.alignment: Qt.AlignHCenter }
                Rectangle {
                    Layout.alignment: Qt.AlignHCenter
                    radius: 8; color: "#1FFFFFFF"; border.color: "#4494A3B8"; border.width: 1
                    implicitWidth: 110; implicitHeight: 28
                    Text { anchors.centerIn: parent; text: "Fechar"; color: colWhite; font.pixelSize: 11; font.bold: true }
                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.pairingOpen = false }
                }
            }
        }
    }

    // GitHub Auto-Update Modal Overlay
    Rectangle {
        visible: EclipseUpdater.dialogOpen
        anchors.fill: parent
        color: "#AA000000"
        z: 35
        MouseArea { anchors.fill: parent }
        Rectangle {
            anchors.centerIn: parent
            width: Math.min(root.width - 80, 520)
            implicitHeight: updCol.implicitHeight + 36
            radius: 16
            color: "#F20E1626"
            border.color: colCyan
            border.width: 2

            ColumnLayout {
                id: updCol
                anchors.fill: parent
                anchors.margins: 18
                spacing: 10

                Text {
                    text: "NOVA ATUALIZAÇÃO"
                    color: colCyanText
                    font.pixelSize: 11
                    font.bold: true
                    font.letterSpacing: 1
                }
                Text {
                    text: EclipseUpdater.releaseTitle
                    color: colWhite
                    font.pixelSize: 18
                    font.bold: true
                    wrapMode: Text.WordWrap
                    Layout.fillWidth: true
                }
                Text {
                    text: "v" + EclipseUpdater.currentVersion + "  →  v" + EclipseUpdater.latestVersion
                          + (EclipseUpdater.assetSizeMb !== "" ? ("  ·  " + EclipseUpdater.assetSizeMb) : "")
                          + "  ·  Windows x64"
                    color: colMuted
                    font.pixelSize: 12
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 160
                    radius: 10
                    color: "#080D18"
                    border.color: "#334155"
                    border.width: 1
                    ScrollView {
                        anchors.fill: parent
                        anchors.margins: 10
                        clip: true
                        TextArea {
                            readOnly: true
                            wrapMode: TextEdit.WordWrap
                            background: null
                            color: "#CBD5E1"
                            font.pixelSize: 12
                            text: EclipseUpdater.releaseNotes !== "" ? EclipseUpdater.releaseNotes : "Nova versão disponível no GitHub."
                        }
                    }
                }

                ColumnLayout {
                    visible: EclipseUpdater.downloading || EclipseUpdater.downloadStatus !== ""
                    Layout.fillWidth: true
                    spacing: 6
                    Text {
                        text: EclipseUpdater.downloadStatus
                        color: colCyanText
                        font.pixelSize: 11
                        Layout.fillWidth: true
                    }
                    Rectangle {
                        Layout.fillWidth: true
                        height: 8
                        radius: 4
                        color: "#1B2A44"
                        Rectangle {
                            width: parent.width * (EclipseUpdater.downloadProgress / 100.0)
                            height: parent.height
                            radius: 4
                            color: colCyan
                        }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    Item { Layout.fillWidth: true }

                    Rectangle {
                        visible: !EclipseUpdater.downloading
                        radius: 8; color: "#14FFFFFF"; border.color: "#3394A3B8"; border.width: 1
                        implicitWidth: ignTxt.implicitWidth + 24; implicitHeight: 32
                        Text { id: ignTxt; anchors.centerIn: parent; text: "Ignorar"; color: colMuted; font.pixelSize: 12; font.bold: true }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: EclipseUpdater.ignoreCurrentUpdate() }
                    }
                    Rectangle {
                        radius: 8; color: "#14FFFFFF"; border.color: "#3394A3B8"; border.width: 1
                        implicitWidth: latTxt.implicitWidth + 24; implicitHeight: 32
                        Text { id: latTxt; anchors.centerIn: parent; text: EclipseUpdater.downloading ? "Cancelar" : "Agora não"; color: colWhite; font.pixelSize: 12; font.bold: true }
                        MouseArea {
                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (EclipseUpdater.downloading) EclipseUpdater.cancelDownload()
                                else EclipseUpdater.dialogOpen = false
                            }
                        }
                    }
                    Rectangle {
                        visible: !EclipseUpdater.downloading
                        radius: 8; color: colCyan; border.color: colCyan; border.width: 1
                        implicitWidth: goTxt.implicitWidth + 26; implicitHeight: 32
                        Text { id: goTxt; anchors.centerIn: parent; text: "Baixar e atualizar"; color: "#070A12"; font.pixelSize: 12; font.bold: true }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: EclipseUpdater.startDownloadAndApply() }
                    }
                }
            }
        }
    }
}
