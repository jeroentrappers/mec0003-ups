import QtQuick
import QtQuick.Controls as QQC2
import org.kde.kirigami as Kirigami
import org.kde.kcmutils as KCM

KCM.SimpleKCM {
    property alias cfg_upsName: upsName.text
    property alias cfg_displayName: displayName.text
    property alias cfg_interval: interval.value
    property alias cfg_nominalPower: nominalPower.value
    property string cfg_compactText

    Kirigami.FormLayout {
        QQC2.TextField {
            id: upsName
            Kirigami.FormData.label: i18n("UPS (upsc name):")
            placeholderText: "ups@localhost"
        }
        QQC2.TextField {
            id: displayName
            Kirigami.FormData.label: i18n("Display name:")
            placeholderText: i18n("UPS")
        }
        QQC2.SpinBox {
            id: interval
            Kirigami.FormData.label: i18n("Refresh every (s):")
            from: 2
            to: 300
        }
        QQC2.SpinBox {
            id: nominalPower
            Kirigami.FormData.label: i18n("Rated power (W):")
            from: 0
            to: 100000
            stepSize: 10
            QQC2.ToolTip.visible: hovered
            QQC2.ToolTip.text: i18n("Used to estimate watts from the load %. 0 hides it.")
        }
        QQC2.ComboBox {
            Kirigami.FormData.label: i18n("Panel shows:")
            model: [
                { value: "charge", text: i18n("Battery charge") },
                { value: "load", text: i18n("Load") },
                { value: "input", text: i18n("Input voltage") },
                { value: "none", text: i18n("Icon only") }
            ]
            textRole: "text"
            valueRole: "value"
            Component.onCompleted: currentIndex = indexOfValue(cfg_compactText)
            onActivated: cfg_compactText = currentValue
        }
    }
}
