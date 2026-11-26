import QtQuick
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.components as PC3
import org.kde.plasma.extras as PlasmaExtras
import org.kde.plasma.plasma5support as P5Support
import org.kde.kirigami as Kirigami

PlasmoidItem {
    id: root

    // ---- data -------------------------------------------------------------
    property var vars: ({})
    property bool haveData: false
    property string errorText: ""
    property date lastUpdate
    property var inputHistory: []
    property var outputHistory: []
    readonly property int historyLength: 120

    readonly property string upsName: Plasmoid.configuration.upsName || "ups@localhost"
    readonly property bool validName: /^[A-Za-z0-9_.@:-]+$/.test(upsName)

    function num(key) {
        const v = parseFloat(vars[key]);
        return isNaN(v) ? NaN : v;
    }

    readonly property var statusFlags: (vars["ups.status"] || "").split(" ").filter(s => s.length)
    readonly property bool onBattery: statusFlags.indexOf("OB") >= 0
    readonly property bool lowBattery: statusFlags.indexOf("LB") >= 0
    readonly property bool online: statusFlags.indexOf("OL") >= 0
    readonly property bool alarm: statusFlags.indexOf("ALARM") >= 0 || statusFlags.indexOf("RB") >= 0
    readonly property bool stale: haveData && errorText.length > 0

    readonly property real charge: num("battery.charge")
    readonly property real load: num("ups.load")
    readonly property real inputV: num("input.voltage")
    readonly property real outputV: num("output.voltage")
    readonly property real nominalV: {
        const n = num("input.voltage.nominal");
        return (isNaN(n) || n <= 0) ? 230 : n;
    }
    readonly property real watts: Plasmoid.configuration.nominalPower > 0 && !isNaN(load)
                                  ? Plasmoid.configuration.nominalPower * load / 100 : NaN

    readonly property string statusText: {
        if (!haveData) return errorText.length ? i18n("Not available") : i18n("Connecting…");
        if (stale) return i18n("No communication");
        if (onBattery && lowBattery) return i18n("On battery – LOW");
        if (onBattery) return i18n("On battery");
        if (alarm) return i18n("Needs attention");
        if (statusFlags.indexOf("BOOST") >= 0) return i18n("Online – boosting");
        if (statusFlags.indexOf("TRIM") >= 0) return i18n("Online – trimming");
        if (statusFlags.indexOf("CHRG") >= 0) return i18n("Online – charging");
        if (online) return i18n("Online");
        return vars["ups.status"] || i18n("Unknown");
    }
    readonly property color statusColor: {
        if (!haveData || stale) return Kirigami.Theme.disabledTextColor;
        if (lowBattery || alarm) return Kirigami.Theme.negativeTextColor;
        if (onBattery) return Kirigami.Theme.neutralTextColor;
        return Kirigami.Theme.positiveTextColor;
    }

    function fmt(v, digits, unit) {
        return isNaN(v) ? "–" : v.toFixed(digits) + (unit ? " " + unit : "");
    }

    function voltageColor(v) {
        if (isNaN(v)) return Kirigami.Theme.textColor;
        const dev = Math.abs(v - nominalV) / nominalV;
        if (dev > 0.15) return Kirigami.Theme.negativeTextColor;
        if (dev > 0.08) return Kirigami.Theme.neutralTextColor;
        return Kirigami.Theme.textColor;
    }

    function pushHistory(list, v) {
        const l = list.slice();
        l.push(v);
        while (l.length > historyLength) l.shift();
        return l;
    }

    function parse(stdout, exitCode) {
        const out = {};
        (stdout || "").split("\n").forEach(line => {
            const i = line.indexOf(": ");
            if (i > 0) out[line.slice(0, i)] = line.slice(i + 2).trim();
        });
        if (exitCode !== 0 || !out["ups.status"]) {
            errorText = (stdout || "").trim() || i18n("upsc returned no data for %1", upsName);
            return;
        }
        vars = out;
        haveData = true;
        errorText = "";
        lastUpdate = new Date();
        inputHistory = pushHistory(inputHistory, num("input.voltage"));
        outputHistory = pushHistory(outputHistory, num("output.voltage"));
    }

    P5Support.DataSource {
        id: executable
        engine: "executable"
        connectedSources: []
        onNewData: (source, data) => {
            disconnectSource(source);
            root.parse(data["stdout"], data["exit code"]);
        }
    }

    Timer {
        interval: Math.max(2, Plasmoid.configuration.interval) * 1000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            if (!root.validName) {
                root.errorText = i18n("Invalid UPS name: %1", root.upsName);
                return;
            }
            executable.connectSource("upsc '" + root.upsName + "' 2>&1");
        }
    }

    // ---- plasmoid properties ---------------------------------------------
    Plasmoid.icon: "battery-ups"
    Plasmoid.status: (onBattery || lowBattery || alarm) ? PlasmaCore.Types.NeedsAttentionStatus
                                                       : PlasmaCore.Types.ActiveStatus
    toolTipMainText: Plasmoid.configuration.displayName || vars["ups.model"] || vars["device.model"] || i18n("UPS")
    toolTipSubText: haveData
        ? i18n("%1\nBattery %2 · Load %3\nIn %4 · Out %5", statusText,
               fmt(charge, 0, "%"), fmt(load, 0, "%"), fmt(inputV, 0, "V"), fmt(outputV, 0, "V"))
        : (errorText || i18n("Connecting…"))

    // ---- panel ------------------------------------------------------------
    compactRepresentation: MouseArea {
        id: compact
        readonly property bool horizontal: Plasmoid.formFactor === PlasmaCore.Types.Horizontal
        readonly property string mode: Plasmoid.configuration.compactText
        readonly property string text: {
            if (!root.haveData) return "";
            switch (mode) {
            case "load": return root.fmt(root.load, 0, "%");
            case "input": return root.fmt(root.inputV, 0, "V");
            case "none": return "";
            default: return root.fmt(root.charge, 0, "%");
            }
        }
        Layout.minimumWidth: horizontal ? row.implicitWidth : Kirigami.Units.iconSizes.small
        Layout.preferredWidth: Layout.minimumWidth
        hoverEnabled: true
        onClicked: root.expanded = !root.expanded

        RowLayout {
            id: row
            anchors.fill: parent
            spacing: Kirigami.Units.smallSpacing

            Kirigami.Icon {
                Layout.fillHeight: true
                Layout.preferredWidth: height
                source: "battery-ups"
                active: compact.containsMouse

                Rectangle {
                    visible: root.haveData
                    width: Math.max(6, parent.width * 0.32)
                    height: width
                    radius: width / 2
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    color: root.statusColor
                    border.color: Kirigami.Theme.backgroundColor
                    border.width: 1
                }
            }
            PC3.Label {
                visible: compact.horizontal && text.length > 0
                text: compact.text
                Layout.fillHeight: true
                verticalAlignment: Text.AlignVCenter
                color: root.onBattery ? root.statusColor : Kirigami.Theme.textColor
            }
        }
    }

    // ---- popup ------------------------------------------------------------
    fullRepresentation: PlasmaExtras.Representation {
        Layout.minimumWidth: Kirigami.Units.gridUnit * 18
        Layout.minimumHeight: Kirigami.Units.gridUnit * 22
        Layout.preferredWidth: Kirigami.Units.gridUnit * 20
        Layout.preferredHeight: Kirigami.Units.gridUnit * 25

        header: PlasmaExtras.PlasmoidHeading {
            RowLayout {
                anchors.fill: parent
                spacing: Kirigami.Units.smallSpacing
                Kirigami.Icon {
                    source: "battery-ups"
                    Layout.preferredWidth: Kirigami.Units.iconSizes.medium
                    Layout.preferredHeight: Kirigami.Units.iconSizes.medium
                }
                ColumnLayout {
                    spacing: 0
                    Layout.fillWidth: true
                    Kirigami.Heading {
                        level: 3
                        text: Plasmoid.configuration.displayName || root.vars["ups.model"]
                              || root.vars["device.model"] || i18n("UPS")
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }
                    PC3.Label {
                        text: root.upsName + (root.vars["ups.firmware"] ? " · fw " + root.vars["ups.firmware"] : "")
                        opacity: 0.7
                        font: Kirigami.Theme.smallFont
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }
                }
                Rectangle {
                    Layout.rightMargin: Kirigami.Units.smallSpacing
                    radius: height / 2
                    color: Qt.alpha(root.statusColor, 0.18)
                    border.color: root.statusColor
                    Layout.preferredHeight: statusLabel.implicitHeight + Kirigami.Units.smallSpacing * 2
                    Layout.preferredWidth: statusLabel.implicitWidth + Kirigami.Units.largeSpacing * 2
                    PC3.Label {
                        id: statusLabel
                        anchors.centerIn: parent
                        text: root.statusText
                        color: root.statusColor
                        font.bold: true
                    }
                }
            }
        }

        ColumnLayout {
            anchors.fill: parent
            spacing: Kirigami.Units.largeSpacing

            PlasmaExtras.PlaceholderMessage {
                visible: !root.haveData
                Layout.fillWidth: true
                Layout.fillHeight: true
                iconName: "battery-ups"
                text: root.errorText.length ? i18n("No UPS data") : i18n("Connecting…")
                explanation: root.errorText
            }

            RowLayout {
                visible: root.haveData
                Layout.fillWidth: true
                Layout.topMargin: Kirigami.Units.smallSpacing
                spacing: Kirigami.Units.largeSpacing

                RingGauge {
                    Layout.fillWidth: true
                    Layout.preferredHeight: Kirigami.Units.gridUnit * 7
                    value: root.charge
                    label: i18n("Battery")
                    valueText: root.fmt(root.charge, 0, "%")
                    subText: root.fmt(root.num("battery.voltage"), 1, "V")
                    color: root.charge < 25 ? Kirigami.Theme.negativeTextColor
                         : root.charge < 50 ? Kirigami.Theme.neutralTextColor
                         : Kirigami.Theme.positiveTextColor
                }
                RingGauge {
                    Layout.fillWidth: true
                    Layout.preferredHeight: Kirigami.Units.gridUnit * 7
                    value: root.load
                    label: i18n("Load")
                    valueText: root.fmt(root.load, 0, "%")
                    subText: isNaN(root.watts) ? "" : "≈ " + root.fmt(root.watts, 0, "W")
                    color: root.load > 90 ? Kirigami.Theme.negativeTextColor
                         : root.load > 70 ? Kirigami.Theme.neutralTextColor
                         : Kirigami.Theme.highlightColor
                }
            }

            GridLayout {
                visible: root.haveData
                Layout.fillWidth: true
                columns: 2
                columnSpacing: Kirigami.Units.smallSpacing
                rowSpacing: Kirigami.Units.smallSpacing

                MetricTile {
                    icon: "go-next"
                    label: i18n("Input")
                    value: root.fmt(root.inputV, 1, "V")
                    valueColor: root.voltageColor(root.inputV)
                }
                MetricTile {
                    icon: "go-previous"
                    label: i18n("Output")
                    value: root.fmt(root.outputV, 1, "V")
                    valueColor: root.voltageColor(root.outputV)
                }
                MetricTile {
                    icon: "office-chart-line"
                    label: i18n("Frequency")
                    value: root.fmt(root.num("input.frequency"), 1, "Hz")
                }
                MetricTile {
                    icon: "temperature-normal"
                    label: i18n("Temperature")
                    value: root.fmt(root.num("ups.temperature"), 1, "°C")
                    valueColor: root.num("ups.temperature") > 45 ? Kirigami.Theme.negativeTextColor
                                                                  : Kirigami.Theme.textColor
                }
            }

            Sparkline {
                visible: root.haveData
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.minimumHeight: Kirigami.Units.gridUnit * 4
                series: [root.inputHistory, root.outputHistory]
                colors: [Kirigami.Theme.highlightColor, Kirigami.Theme.positiveTextColor]
                names: [i18n("Input"), i18n("Output")]
                unit: "V"
                sampleSeconds: Math.max(2, Plasmoid.configuration.interval)
            }

            PC3.Label {
                visible: root.haveData
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignRight
                font: Kirigami.Theme.smallFont
                opacity: 0.6
                text: root.stale ? root.errorText
                                 : i18n("Updated %1", Qt.formatTime(root.lastUpdate, "HH:mm:ss"))
                elide: Text.ElideRight
            }
        }
    }
}
