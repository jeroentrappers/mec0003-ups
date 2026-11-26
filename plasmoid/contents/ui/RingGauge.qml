import QtQuick
import QtQuick.Shapes
import org.kde.plasma.components as PC3
import org.kde.kirigami as Kirigami

Item {
    id: gauge

    property real value: NaN        // 0..100
    property string label
    property string valueText
    property string subText
    property color color: Kirigami.Theme.highlightColor

    readonly property real size: Math.min(width, height)
    readonly property real thickness: Math.max(6, size * 0.09)
    readonly property real startAngle: 135
    readonly property real sweep: 270
    readonly property real fraction: isNaN(value) ? 0 : Math.max(0, Math.min(100, value)) / 100

    property real animatedFraction: fraction
    Behavior on animatedFraction {
        NumberAnimation { duration: Kirigami.Units.longDuration; easing.type: Easing.OutCubic }
    }

    Shape {
        anchors.centerIn: parent
        width: gauge.size
        height: gauge.size
        preferredRendererType: Shape.CurveRenderer

        ShapePath {
            fillColor: "transparent"
            strokeColor: Qt.alpha(Kirigami.Theme.textColor, 0.12)
            strokeWidth: gauge.thickness
            capStyle: ShapePath.RoundCap
            PathAngleArc {
                centerX: gauge.size / 2; centerY: gauge.size / 2
                radiusX: (gauge.size - gauge.thickness) / 2; radiusY: radiusX
                startAngle: gauge.startAngle
                sweepAngle: gauge.sweep
            }
        }
        ShapePath {
            fillColor: "transparent"
            strokeColor: gauge.color
            strokeWidth: gauge.thickness
            capStyle: ShapePath.RoundCap
            PathAngleArc {
                centerX: gauge.size / 2; centerY: gauge.size / 2
                radiusX: (gauge.size - gauge.thickness) / 2; radiusY: radiusX
                startAngle: gauge.startAngle
                sweepAngle: Math.max(0.01, gauge.sweep * gauge.animatedFraction)
            }
        }
    }

    Column {
        anchors.centerIn: parent
        spacing: 0
        PC3.Label {
            anchors.horizontalCenter: parent.horizontalCenter
            text: gauge.valueText
            font.pixelSize: gauge.size * 0.22
            font.weight: Font.DemiBold
        }
        PC3.Label {
            anchors.horizontalCenter: parent.horizontalCenter
            text: gauge.subText
            visible: text.length > 0
            opacity: 0.7
            font: Kirigami.Theme.smallFont
        }
    }

    PC3.Label {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        text: gauge.label
        opacity: 0.8
    }
}
