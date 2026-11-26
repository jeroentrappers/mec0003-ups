import QtQuick
import QtQuick.Layouts
import org.kde.plasma.components as PC3
import org.kde.kirigami as Kirigami

Rectangle {
    id: tile

    property string icon
    property string label
    property string value
    property color valueColor: Kirigami.Theme.textColor

    Layout.fillWidth: true
    implicitHeight: content.implicitHeight + Kirigami.Units.largeSpacing * 2
    radius: Kirigami.Units.cornerRadius
    color: Qt.alpha(Kirigami.Theme.textColor, 0.05)
    border.color: Qt.alpha(Kirigami.Theme.textColor, 0.08)

    RowLayout {
        id: content
        anchors.fill: parent
        anchors.margins: Kirigami.Units.largeSpacing
        spacing: Kirigami.Units.smallSpacing

        Kirigami.Icon {
            source: tile.icon
            Layout.preferredWidth: Kirigami.Units.iconSizes.smallMedium
            Layout.preferredHeight: Kirigami.Units.iconSizes.smallMedium
            opacity: 0.7
        }
        ColumnLayout {
            spacing: 0
            Layout.fillWidth: true
            PC3.Label {
                text: tile.label
                opacity: 0.7
                font: Kirigami.Theme.smallFont
            }
            PC3.Label {
                text: tile.value
                color: tile.valueColor
                font.weight: Font.DemiBold
                font.pointSize: Kirigami.Theme.defaultFont.pointSize * 1.2
            }
        }
    }
}
